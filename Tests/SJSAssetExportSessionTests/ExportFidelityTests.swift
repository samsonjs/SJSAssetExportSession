//
//  ExportFidelityTests.swift
//  SJSAssetExportSessionTests
//
//  Created by Sami Samhuri on 2026-10-07.
//

import AVFoundation
import SJSAssetExportSession
import Testing

/// What an export keeps from its source. Several of these only differ on iOS, so they're worth
/// running on a device or simulator as well as on macOS.
final class ExportFidelityTests: BaseTests {
    @Test func test_hdr_source_exports_10_bit() async throws {
        let sourceURL = resourceURL(named: "test-4k-hdr-hevc-30fps.mov")
        let destinationURL = makeTemporaryURL()

        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: sourceURL),
            timeRange: CMTimeRange(start: .zero, duration: .seconds(1)),
            video: .codec(.hevc, width: 1280, height: 720).color(.hdr),
            to: destinationURL.url,
            as: .mp4
        )

        #expect(try await bitsPerComponent(of: destinationURL.url) == 10)
    }

    @Test func test_sdr_export_stays_8_bit() async throws {
        let sourceURL = resourceURL(named: "test-4k-hdr-hevc-30fps.mov")
        let destinationURL = makeTemporaryURL()

        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: sourceURL),
            timeRange: CMTimeRange(start: .zero, duration: .seconds(1)),
            video: .codec(.hevc, width: 1280, height: 720).color(.sdr),
            to: destinationURL.url,
            as: .mp4
        )

        #expect(try await bitsPerComponent(of: destinationURL.url) == 8)
    }

    @Test func test_hdr_source_exports_10_bit_with_no_colour_setting() async throws {
        let sourceURL = resourceURL(named: "test-4k-hdr-hevc-30fps.mov")
        let destinationURL = makeTemporaryURL()

        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: sourceURL),
            timeRange: CMTimeRange(start: .zero, duration: .seconds(1)),
            video: .codec(.hevc, width: 1280, height: 720),
            to: destinationURL.url,
            as: .mp4
        )

        #expect(try await bitsPerComponent(of: destinationURL.url) == 10)
    }

    @Test func test_no_colour_setting_preserves_the_sources_colour() async throws {
        let sourceURL = resourceURL(named: "test-720p-hdr-pq-hevc-30fps.mov")
        let destinationURL = makeTemporaryURL()

        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: sourceURL),
            timeRange: CMTimeRange(start: .zero, duration: .seconds(1)),
            video: .codec(.hevc, width: 1280, height: 720),
            to: destinationURL.url,
            as: .mp4
        )

        #expect(try await bitsPerComponent(of: destinationURL.url) == 10)
        let sourceFormat = try await videoFormat(of: sourceURL)
        let exportedFormat = try await videoFormat(of: destinationURL.url)
        #expect(exportedFormat.extensions[.colorPrimaries] == sourceFormat.extensions[.colorPrimaries])
        #expect(exportedFormat.extensions[.transferFunction] == sourceFormat.extensions[.transferFunction])
        #expect(exportedFormat.extensions[.yCbCrMatrix] == sourceFormat.extensions[.yCbCrMatrix])
    }

    @Test func test_hdr_colour_setting_preserves_a_pq_sources_transfer() async throws {
        let sourceURL = resourceURL(named: "test-720p-hdr-pq-hevc-30fps.mov")
        let destinationURL = makeTemporaryURL()

        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: sourceURL),
            timeRange: CMTimeRange(start: .zero, duration: .seconds(1)),
            video: .codec(.hevc, width: 1280, height: 720).color(.hdr),
            to: destinationURL.url,
            as: .mp4
        )

        #expect(try await bitsPerComponent(of: destinationURL.url) == 10)
        let sourceFormat = try await videoFormat(of: sourceURL)
        let exportedFormat = try await videoFormat(of: destinationURL.url)
        #expect(exportedFormat.extensions[.colorPrimaries] == sourceFormat.extensions[.colorPrimaries])
        #expect(exportedFormat.extensions[.transferFunction] == sourceFormat.extensions[.transferFunction])
        #expect(exportedFormat.extensions[.yCbCrMatrix] == sourceFormat.extensions[.yCbCrMatrix])
    }

    @Test func test_h264_hdr_source_tone_maps_to_sdr() async throws {
        let sourceURL = resourceURL(named: "test-4k-hdr-hevc-30fps.mov")
        let destinationURL = makeTemporaryURL()

        // The frames the composition hands over, before H.264 encoding: comparing them across
        // the two exports keeps the comparison off the encoder, whose output isn't stable
        // enough between two runs to compare byte for byte.
        let toneMappedLuma = SendableWrapper<[UInt8]?>(nil)
        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: sourceURL),
            timeRange: CMTimeRange(start: .zero, duration: .seconds(1)),
            video: .codec(.h264, width: 1280, height: 720),
            drawFrame: { frame in
                // The first frame at or after 0.5 s, so the capture doesn't need a frame to
                // land exactly on the target time.
                guard toneMappedLuma.value == nil, frame.presentationTime.seconds >= 0.5 else { return }
                toneMappedLuma.value = lumaPlane(of: frame.pixelBuffer)
            },
            to: destinationURL.url,
            as: .mp4
        )

        // H.264 encodes 8-bit and can't carry HDR colour: the HDR source is tone-mapped to
        // BT.709 instead of being squeezed into 8-bit frames under its own tags.
        #expect(try await bitsPerComponent(of: destinationURL.url) == 8)
        let exportedFormat = try await videoFormat(of: destinationURL.url)
        #expect(exportedFormat.extensions[.colorPrimaries] == .colorPrimaries(.itu_R_709_2))
        #expect(exportedFormat.extensions[.transferFunction] == .transferFunction(.itu_R_709_2))
        #expect(exportedFormat.extensions[.yCbCrMatrix] == .yCbCrMatrix(.itu_R_709_2))

        // The pixels are converted, not just retagged: the frames match an explicit .sdr
        // export's, which AVFoundation tone-maps through the same reader conversion. A retag
        // without conversion would hand the artist the HDR frames' own 10-bit values.
        let sdrLuma = SendableWrapper<[UInt8]?>(nil)
        let sdrDestinationURL = makeTemporaryURL(function: "test_h264_hdr_source_tone_maps_to_sdr_sdr_export")
        try await ExportSession().export(
            asset: makeAsset(url: sourceURL),
            timeRange: CMTimeRange(start: .zero, duration: .seconds(1)),
            video: .codec(.h264, width: 1280, height: 720).color(.sdr),
            drawFrame: { frame in
                guard sdrLuma.value == nil, frame.presentationTime.seconds >= 0.5 else { return }
                sdrLuma.value = lumaPlane(of: frame.pixelBuffer)
            },
            to: sdrDestinationURL.url,
            as: .mp4
        )
        #expect(toneMappedLuma.value != nil)
        #expect(toneMappedLuma.value == sdrLuma.value)
    }

    @Test func test_h264_hdr_colour_setting_throws() async throws {
        let sourceURL = resourceURL(named: "test-720p-hdr-pq-hevc-30fps.mov")
        let destinationURL = makeTemporaryURL()

        let subject = ExportSession()
        try await #require(throws: ExportSession.Error.setupFailure(.h264HdrIncompatible)) {
            try await subject.export(
                asset: makeAsset(url: sourceURL),
                timeRange: CMTimeRange(start: .zero, duration: .seconds(1)),
                video: .codec(.h264, width: 1280, height: 720).color(.hdr),
                to: destinationURL.url,
                as: .mp4
            )
        }
    }

    @Test func test_disabled_source_track_does_not_choose_the_exported_colour() async throws {
        let sdrURL = resourceURL(named: "test-720p-h264-24fps.mov")
        let pqURL = resourceURL(named: "test-720p-hdr-pq-hevc-30fps.mov")
        // The source assets have to outlive the composition: insertTimeRange reads through the
        // source track's asset, and a deallocated one fails the export with an inscrutable -12780.
        let sdrAsset = makeAsset(url: sdrURL)
        let pqAsset = makeAsset(url: pqURL)
        let composition = AVMutableComposition()
        let disabledTrack = try #require(
            composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        )
        let sdrSource = try #require(try await sdrAsset.loadTracks(withMediaType: .video).first)
        try disabledTrack.insertTimeRange(CMTimeRange(start: .zero, duration: .seconds(1)), of: sdrSource, at: .zero)
        disabledTrack.isEnabled = false
        let pqTrack = try #require(
            composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        )
        let pqSource = try #require(try await pqAsset.loadTracks(withMediaType: .video).first)
        try pqTrack.insertTimeRange(CMTimeRange(start: .zero, duration: .seconds(2)), of: pqSource, at: .zero)

        let firstSecond = CMTimeRange(start: .zero, duration: .seconds(1))
        let destinationURL = makeTemporaryURL()
        try await ExportSession().export(
            asset: composition,
            timeRange: firstSecond,
            video: .codec(.hevc, width: 1280, height: 720),
            to: destinationURL.url,
            as: .mp4
        )

        // The disabled SDR track isn't exported, so the enabled PQ track chooses the colour.
        #expect(try await bitsPerComponent(of: destinationURL.url) == 10)
        let referenceFormat = try await videoFormat(of: pqURL)
        let exportedFormat = try await videoFormat(of: destinationURL.url)
        #expect(exportedFormat.extensions[.colorPrimaries] == referenceFormat.extensions[.colorPrimaries])
        #expect(exportedFormat.extensions[.transferFunction] == referenceFormat.extensions[.transferFunction])
        #expect(exportedFormat.extensions[.yCbCrMatrix] == referenceFormat.extensions[.yCbCrMatrix])
    }

    @Test func test_exported_colour_follows_the_time_range() async throws {
        let sdrURL = resourceURL(named: "test-720p-h264-24fps.mov")
        let pqURL = resourceURL(named: "test-720p-hdr-pq-hevc-30fps.mov")
        let oneSecond = CMTimeRange(start: .zero, duration: .seconds(1))
        let twoSecond = CMTimeRange(start: .zero, duration: .seconds(2))
        let composition = try await makeOneTrackComposition([
            (source: sdrURL, range: oneSecond, at: .zero),
            (source: pqURL, range: twoSecond, at: .seconds(1)),
        ])

        // Trimmed to just the PQ segment.
        let destinationURL = makeTemporaryURL()
        try await ExportSession().export(
            asset: composition,
            timeRange: CMTimeRange(start: .seconds(1), duration: .seconds(1)),
            video: .codec(.hevc, width: 1280, height: 720),
            to: destinationURL.url,
            as: .mp4
        )

        #expect(try await bitsPerComponent(of: destinationURL.url) == 10)
        let referenceFormat = try await videoFormat(of: pqURL)
        let exportedFormat = try await videoFormat(of: destinationURL.url)
        #expect(exportedFormat.extensions[.colorPrimaries] == referenceFormat.extensions[.colorPrimaries])
        #expect(exportedFormat.extensions[.transferFunction] == referenceFormat.extensions[.transferFunction])
        #expect(exportedFormat.extensions[.yCbCrMatrix] == referenceFormat.extensions[.yCbCrMatrix])
    }

    @Test func test_exported_colour_prefers_hdr_over_a_leading_sdr_segment() async throws {
        let sdrURL = resourceURL(named: "test-720p-h264-24fps.mov")
        let pqURL = resourceURL(named: "test-720p-hdr-pq-hevc-30fps.mov")
        let oneSecond = CMTimeRange(start: .zero, duration: .seconds(1))
        let composition = try await makeOneTrackComposition([
            (source: sdrURL, range: oneSecond, at: .zero),
            (source: pqURL, range: oneSecond, at: .seconds(1)),
        ])

        let destinationURL = makeTemporaryURL()
        try await ExportSession().export(
            asset: composition,
            timeRange: CMTimeRange(start: .zero, duration: .seconds(2)),
            video: .codec(.hevc, width: 1280, height: 720),
            to: destinationURL.url,
            as: .mp4
        )

        // The export spans an SDR segment and a PQ segment: the HDR segment decides the colour
        // whatever the segment order, and the PQ frames stay 10-bit instead of being squeezed
        // into 8-bit SDR frames. The paired test covers the other order.
        #expect(try await bitsPerComponent(of: destinationURL.url) == 10)
        let referenceFormat = try await videoFormat(of: pqURL)
        let exportedFormat = try await videoFormat(of: destinationURL.url)
        #expect(exportedFormat.extensions[.transferFunction] == referenceFormat.extensions[.transferFunction])
    }

    @Test func test_exported_colour_prefers_hdr_over_a_trailing_sdr_segment() async throws {
        let sdrURL = resourceURL(named: "test-720p-h264-24fps.mov")
        let pqURL = resourceURL(named: "test-720p-hdr-pq-hevc-30fps.mov")
        let oneSecond = CMTimeRange(start: .zero, duration: .seconds(1))
        let composition = try await makeOneTrackComposition([
            (source: pqURL, range: oneSecond, at: .zero),
            (source: sdrURL, range: oneSecond, at: .seconds(1)),
        ])

        let destinationURL = makeTemporaryURL()
        try await ExportSession().export(
            asset: composition,
            timeRange: CMTimeRange(start: .zero, duration: .seconds(2)),
            video: .codec(.hevc, width: 1280, height: 720),
            to: destinationURL.url,
            as: .mp4
        )

        #expect(try await bitsPerComponent(of: destinationURL.url) == 10)
        let referenceFormat = try await videoFormat(of: pqURL)
        let exportedFormat = try await videoFormat(of: destinationURL.url)
        #expect(exportedFormat.extensions[.transferFunction] == referenceFormat.extensions[.transferFunction])
    }

    @Test func test_plain_track_with_no_media_in_the_range_does_not_choose_the_colour() async throws {
        // A remuxed file with an SDR track over [0,1] and a PQ track over [0,2]: a trim past
        // the SDR track's end exports only PQ frames, and they choose the colour.
        let sourceURL = resourceURL(named: "test-720p-twotrack-sdr-pq.mov")
        let destinationURL = makeTemporaryURL()

        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: sourceURL),
            timeRange: CMTimeRange(start: .seconds(1.25), duration: .seconds(0.5)),
            video: .codec(.hevc, width: 1280, height: 720),
            to: destinationURL.url,
            as: .mp4
        )

        #expect(try await bitsPerComponent(of: destinationURL.url) == 10)
        let referenceFormat = try await videoFormat(of: resourceURL(named: "test-720p-hdr-pq-hevc-30fps.mov"))
        let exportedFormat = try await videoFormat(of: destinationURL.url)
        #expect(exportedFormat.extensions[.transferFunction] == referenceFormat.extensions[.transferFunction])
        #expect(exportedFormat.extensions[.colorPrimaries] == referenceFormat.extensions[.colorPrimaries])
    }

    @Test func test_export_survives_a_missing_segment_source_file() async throws {
        // A trim that lands in a segment whose source file can't be reopened must not fail the
        // export, and the colour must come from that segment: the track's first format
        // describes the whole track, not the segment the trim lands in.
        let sdrURL = resourceURL(named: "test-720p-h264-24fps.mov")
        let pqURL = resourceURL(named: "test-720p-hdr-pq-hevc-30fps.mov")
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let pqCopyURL = directory.appendingPathComponent("pq-source.mov")
        try FileManager.default.copyItem(at: pqURL, to: pqCopyURL)

        let oneSecond = CMTimeRange(start: .zero, duration: .seconds(1))
        let composition = try await makeOneTrackComposition([
            (source: sdrURL, range: oneSecond, at: .zero),
            (source: pqCopyURL, range: oneSecond, at: .seconds(1)),
        ])

        // The PQ file moves after the composition is built, so its segment's source lookup
        // fails while the SDR segment ahead of it still describes the track's first format.
        try FileManager.default.moveItem(at: pqCopyURL, to: directory.appendingPathComponent("gone.mov"))

        let destinationURL = makeTemporaryURL()
        try await ExportSession().export(
            asset: composition,
            timeRange: CMTimeRange(start: .seconds(1), duration: .seconds(0.5)),
            video: .codec(.hevc, width: 1280, height: 720),
            to: destinationURL.url,
            as: .mp4
        )

        // The trim lands in the PQ segment: the export keeps its 10-bit PQ colour.
        #expect(try await bitsPerComponent(of: destinationURL.url) == 10)
        let referenceFormat = try await videoFormat(of: pqURL)
        let exportedFormat = try await videoFormat(of: destinationURL.url)
        #expect(exportedFormat.extensions[.transferFunction] == referenceFormat.extensions[.transferFunction])
        #expect(exportedFormat.extensions[.colorPrimaries] == referenceFormat.extensions[.colorPrimaries])
    }

    @Test func test_hdr_colour_setting_fills_in_undeclared_source_colour() async throws {
        let sourceURL = resourceURL(named: "test-720p-hdr-pq-incomplete-hevc-30fps.mov")
        let destinationURL = makeTemporaryURL()

        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: sourceURL),
            timeRange: CMTimeRange(start: .zero, duration: .seconds(1)),
            video: .codec(.hevc, width: 1280, height: 720).color(.hdr),
            to: destinationURL.url,
            as: .mp4
        )

        #expect(try await bitsPerComponent(of: destinationURL.url) == 10)
        // The source declares only its transfer function; the BT.2020 defaults fill the rest.
        let sourceFormat = try await videoFormat(of: sourceURL)
        let completeFormat = try await videoFormat(of: resourceURL(named: "test-720p-hdr-pq-hevc-30fps.mov"))
        let exportedFormat = try await videoFormat(of: destinationURL.url)
        #expect(exportedFormat.extensions[.transferFunction] == sourceFormat.extensions[.transferFunction])
        #expect(exportedFormat.extensions[.colorPrimaries] == completeFormat.extensions[.colorPrimaries])
        #expect(exportedFormat.extensions[.yCbCrMatrix] == completeFormat.extensions[.yCbCrMatrix])
    }

    @Test func test_hdr_colour_setting_fills_in_a_missing_matrix() async throws {
        let sourceURL = resourceURL(named: "test-720p-hdr-pq-no-matrix-hevc-30fps.mov")
        let destinationURL = makeTemporaryURL()

        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: sourceURL),
            timeRange: CMTimeRange(start: .zero, duration: .seconds(1)),
            video: .codec(.hevc, width: 1280, height: 720).color(.hdr),
            to: destinationURL.url,
            as: .mp4
        )

        #expect(try await bitsPerComponent(of: destinationURL.url) == 10)
        // The source declares its primaries and transfer function but no matrix; the BT.2020
        // default fills the matrix, and the writer gets all three keys it requires.
        let sourceFormat = try await videoFormat(of: sourceURL)
        let completeFormat = try await videoFormat(of: resourceURL(named: "test-720p-hdr-pq-hevc-30fps.mov"))
        let exportedFormat = try await videoFormat(of: destinationURL.url)
        #expect(exportedFormat.extensions[.colorPrimaries] == sourceFormat.extensions[.colorPrimaries])
        #expect(exportedFormat.extensions[.transferFunction] == sourceFormat.extensions[.transferFunction])
        #expect(exportedFormat.extensions[.yCbCrMatrix] == completeFormat.extensions[.yCbCrMatrix])
    }

    @Test func test_h264_wide_gamut_sdr_source_keeps_its_primaries() async throws {
        let sourceURL = resourceURL(named: "test-720p-sdr-p3-h264-30fps.mov")
        let destinationURL = makeTemporaryURL()

        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: sourceURL),
            timeRange: CMTimeRange(start: .zero, duration: .seconds(1)),
            video: .codec(.h264, width: 1280, height: 720),
            to: destinationURL.url,
            as: .mp4
        )

        // Only HDR sources convert for H.264; a wide-gamut SDR source keeps its colour.
        #expect(try await bitsPerComponent(of: destinationURL.url) == 8)
        let sourceFormat = try await videoFormat(of: sourceURL)
        let exportedFormat = try await videoFormat(of: destinationURL.url)
        #expect(exportedFormat.extensions[.colorPrimaries] == sourceFormat.extensions[.colorPrimaries])
        #expect(exportedFormat.extensions[.transferFunction] == sourceFormat.extensions[.transferFunction])
        #expect(exportedFormat.extensions[.yCbCrMatrix] == sourceFormat.extensions[.yCbCrMatrix])
    }

    @Test func test_sdr_source_with_no_colour_setting_stays_8_bit() async throws {
        let video = try await TestVideo.make()
        let destinationURL = makeTemporaryURL()

        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: video.url.url),
            timeRange: CMTimeRange(start: .zero, duration: video.duration),
            video: .codec(.hevc, width: 1280, height: 720),
            to: destinationURL.url,
            as: .mp4
        )

        #expect(try await bitsPerComponent(of: destinationURL.url) == 8)
    }

    // MARK: - Helpers

    private func bitsPerComponent(of url: URL) async throws -> Int {
        let track = try #require(try await AVURLAsset(url: url).loadTracks(withMediaType: .video).first)
        let format = try #require(try await track.load(.formatDescriptions).first)
        let bits = CMFormatDescriptionGetExtension(format, extensionKey: kCMFormatDescriptionExtension_BitsPerComponent)
        return (bits as? NSNumber)?.intValue ?? 8
    }

    private func videoFormat(of url: URL) async throws -> CMFormatDescription {
        let track = try #require(try await AVURLAsset(url: url).loadTracks(withMediaType: .video).first)
        return try #require(try await track.load(.formatDescriptions).first)
    }

    /// A composition with one video track holding the given segments in order: each segment
    /// takes `range` from its source URL's first video track and places it at `at` on the
    /// composition's timeline.
    private func makeOneTrackComposition(
        _ segments: [(source: URL, range: CMTimeRange, at: CMTime)]
    ) async throws -> sending AVMutableComposition {
        let composition = AVMutableComposition()
        let track = try #require(
            composition.addMutableTrack(
                withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid
            )
        )
        for segment in segments {
            let asset = makeAsset(url: segment.source)
            let source = try #require(try await asset.loadTracks(withMediaType: .video).first)
            try track.insertTimeRange(segment.range, of: source, at: segment.at)
        }
        return composition
    }
}

/// The luma pixels of a frame drawFrame hands over, copied out so it can be compared after
/// the export finishes. Rows are copied a width at a time: the plane's bytes per row can
/// exceed its width, and the padding isn't part of the picture. A free function because the
/// drawFrame closure can't capture the test.
private func lumaPlane(of buffer: CVPixelBuffer) -> [UInt8] {
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    let plane = CVPixelBufferGetBaseAddressOfPlane(buffer, 0)!
    let bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
    let width = CVPixelBufferGetWidthOfPlane(buffer, 0)
    let height = CVPixelBufferGetHeightOfPlane(buffer, 0)
    var bytes = [UInt8](repeating: 0, count: width * height)
    bytes.withUnsafeMutableBytes { destination in
        guard let luma = destination.baseAddress else { return }
        for row in 0..<height {
            memcpy(luma.advanced(by: row * width), plane.advanced(by: row * bytesPerRow), width)
        }
    }
    return bytes
}
