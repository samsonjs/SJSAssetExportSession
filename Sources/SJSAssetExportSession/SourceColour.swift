//
//  SourceColour.swift
//  SJSAssetExportSession
//
//  Created by Sami Samhuri on 2026-12-23.
//

import AVFoundation

/// The colour a source video track declares, as `AVVideo*` string constants — the format
/// description's extensions carry the same strings. A field is nil when the source doesn't
/// declare that part of its colour.
struct SourceColour {
    let colorPrimaries: String?
    let transferFunction: String?
    let yCbCrMatrix: String?

    init(
        colorPrimaries: String? = nil,
        transferFunction: String? = nil,
        yCbCrMatrix: String? = nil
    ) {
        self.colorPrimaries = colorPrimaries
        self.transferFunction = transferFunction
        self.yCbCrMatrix = yCbCrMatrix
    }

    var isHDR: Bool {
        switch transferFunction {
        case AVVideoTransferFunction_ITU_R_2100_HLG, AVVideoTransferFunction_SMPTE_ST_2084_PQ: true
        default: false
        }
    }

    /// As an `AVVideoColorPropertiesKey` dictionary holding the parts the source declares.
    var properties: [String: any Sendable] {
        var result: [String: any Sendable] = [:]
        if let colorPrimaries {
            result[AVVideoColorPrimariesKey] = colorPrimaries
        }
        if let transferFunction {
            result[AVVideoTransferFunctionKey] = transferFunction
        }
        if let yCbCrMatrix {
            result[AVVideoYCbCrMatrixKey] = yCbCrMatrix
        }
        return result
    }

    /// The colour a format description declares.
    static func declared(in format: CMFormatDescription) -> SourceColour {
        func declared(_ key: CFString) -> String? {
            CMFormatDescriptionGetExtension(format, extensionKey: key) as? String
        }
        return SourceColour(
            colorPrimaries: declared(kCMFormatDescriptionExtension_ColorPrimaries),
            transferFunction: declared(kCMFormatDescriptionExtension_TransferFunction),
            yCbCrMatrix: declared(kCMFormatDescriptionExtension_YCbCrMatrix)
        )
    }
}

extension AVAsset {
    /// The colour of the source's exported video: the first enabled track that contributes to
    /// the exported time range, or an empty ``SourceColour`` when no track does. A track
    /// contributes through the segments that land in the range; without a range, any non-empty
    /// segment counts. When a range spans both an HDR segment and an SDR one, the HDR segment
    /// decides whatever the segment order, so the export doesn't squeeze HDR frames into SDR
    /// frames by accident of where the segments sit.
    func sourceVideoColour(timeRange: CMTimeRange? = nil) async throws -> SourceColour {
        var first: SourceColour?
        for track in try await loadTracks(withMediaType: .video) {
            guard try await track.load(.isEnabled) else { continue }
            for colour in try await track.exportedColours(timeRange: timeRange) {
                if colour.isHDR {
                    // An HDR segment decides whatever the order — first among equals.
                    return colour
                }
                if first == nil {
                    first = colour
                }
            }
        }
        return first ?? SourceColour()
    }
}

private extension AVAssetTrack {
    /// The colour each part of this track contributes to the export, in order, or nothing when
    /// no part lands in the time range. A plain track contributes through its segments: a track
    /// whose media misses the range — a remuxed file's first track ending before the export's
    /// cut, say — contributes nothing. A composition track contributes through the segments
    /// that land in the range, read from those segments' source tracks.
    func exportedColours(timeRange: CMTimeRange?) async throws -> [SourceColour] {
        if let compositionTrack = self as? AVCompositionTrack {
            return try await compositionTrack.segmentColours(timeRange: timeRange)
        }
        for segment in try await load(.segments) {
            guard !segment.isEmpty else { continue }
            if let timeRange, !segment.timeMapping.target.overlaps(timeRange) { continue }
            guard let format = try await load(.formatDescriptions).first else { return [] }
            return [.declared(in: format)]
        }
        return []
    }
}

private extension AVCompositionTrack {
    /// The colour of each segment that lands in the exported time range, in order. A segment's
    /// target range is its span on the composition's timeline, so this reads the track's
    /// structure without decoding any of it.
    func segmentColours(timeRange: CMTimeRange?) async throws -> [SourceColour] {
        var colours: [SourceColour] = []
        for segment in segments {
            guard !segment.isEmpty else { continue }
            if let timeRange, !segment.timeMapping.target.overlaps(timeRange) { continue }
            if let colour = try await segmentColour(timeRange: timeRange, segment: segment) {
                colours.append(colour)
            }
        }
        return colours
    }

    /// The colour one contributing segment exports as, from the first of three sources that
    /// can describe it: the segment's source track, the composition's cached format for the
    /// segment's part of the range, or — last, and describing the whole track rather than the
    /// segment — the track's first format.
    func segmentColour(
        timeRange: CMTimeRange?,
        segment: AVCompositionTrackSegment
    ) async throws -> SourceColour? {
        if let sourceTrack = try await reopenedSourceTrack(segment),
           let format = try await sourceTrack.load(.formatDescriptions).first {
            return .declared(in: format)
        }
        if let format = try await cachedSegmentFormat(timeRange: timeRange, segment: segment) {
            return .declared(in: format)
        }
        if let format = try await load(.formatDescriptions).first {
            return .declared(in: format)
        }
        return nil
    }

    /// The segment's source track, reopened from the URL the segment names. Nil when the file
    /// can't be reopened — a moved file, say — so the caller falls through to the next source
    /// of the segment's format. Cancellation propagates.
    func reopenedSourceTrack(
        _ segment: AVCompositionTrackSegment
    ) async throws -> AVAssetTrack? {
        try await nilOnFailure {
            try await segment.sourceTrack()
        }
    }

    /// The format the composition caches for the segment's intersection with the export
    /// range, read through a temporary composition track holding only that intersection. Nil
    /// when the temporary track can't be built, for the same reason as `reopenedSourceTrack`.
    /// Cancellation propagates.
    func cachedSegmentFormat(
        timeRange: CMTimeRange?,
        segment: AVCompositionTrackSegment
    ) async throws -> CMFormatDescription? {
        try await nilOnFailure {
            let range = timeRange.map { segment.timeMapping.target.intersection($0) }
                ?? segment.timeMapping.target
            let composition = AVMutableComposition()
            let track = composition.addMutableTrack(
                withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid
            )
            guard let track else { return nil }
            try track.insertTimeRange(range, of: self, at: .zero)
            return try await track.load(.formatDescriptions).first
        }
    }
}

/// Runs `operation`, treating any failure other than cancellation as "no result" so the
/// caller can fall through to the next way of learning something. Cancellation propagates.
private func nilOnFailure<T>(
    _ operation: () async throws -> T?
) async throws -> T? {
    do {
        return try await operation()
    } catch is CancellationError {
        throw CancellationError()
    } catch {
        return nil
    }
}

private extension AVCompositionTrackSegment {
    /// The segment's source track, found by its URL and track ID. Nil when the segment names
    /// no file, or the file no longer holds that track.
    func sourceTrack() async throws -> AVAssetTrack? {
        guard let sourceURL else { return nil }
        return try await AVURLAsset(url: sourceURL)
            .loadTracks(withMediaType: .video)
            .first { $0.trackID == sourceTrackID }
    }
}

private extension CMTimeRange {
    /// Whether two ranges share at least one instant. Ranges that only touch — one ends where
    /// the next starts — don't overlap, so a trim that stops at a segment boundary exports
    /// only the segment it lands in.
    func overlaps(_ other: CMTimeRange) -> Bool {
        !intersection(other).isEmpty
    }
}
