//
//  SampleWriter.swift
//  SJSAssetExportSession
//
//  Created by Sami Samhuri on 2024-07-03.
//

import AVFoundation.AVAsset
import OSLog

private let log = Logger(subsystem: "SJSAssetExportSession", category: "SampleWriter")

actor SampleWriter {
    typealias Error = ExportSession.Error

    // MARK: - Actor executor

    private let queue = DispatchSerialQueue(
        label: "SJSAssetExportSession.SampleWriter",
        qos: .userInitiated
    )

    // Execute this actor on the same queue we use to request media data so we can use
    // `assumeIsolated` to ensure that we serialize access to our state without creating
    // tasks and doing lots of needless context-switching.
    public nonisolated var unownedExecutor: UnownedSerialExecutor {
        queue.asUnownedSerialExecutor()
    }

    private let progressContinuation: AsyncStream<Float>.Continuation

    // MARK: Inputs

    private let audioOutputSettings: [String: any Sendable]?
    private let audioMix: AVAudioMix?
    private let videoOutputSettings: [String: any Sendable]
    private let videoComposition: AVVideoComposition?
    private let timeRange: CMTimeRange

    // MARK: Internal state

    private var reader: AVAssetReader?
    private var writer: AVAssetWriter?
    /// The audio, and with passthrough the metadata that describes it, each written to its own input.
    private var audioLanes: [Lane] = []
    private var videoOutput: AVAssetReaderVideoCompositionOutput?
    private var videoInput: AVAssetWriterInput?
    private var videoFrames: VideoFrameSource?
    private var videoFrameError: (any Swift.Error)?
    private var latestProgress: Float = 0
    private var isAudioFinished: Bool { audioLanes.allSatisfy(\.isFinished) }
    private var isVideoFinished = false

    nonisolated init(
        asset: sending AVAsset,
        audioOutputSettings: sending [String: any Sendable]?,
        audioMix: sending AVAudioMix?,
        videoOutputSettings: sending [String: any Sendable],
        videoComposition: sending AVVideoComposition,
        scaleMode: VideoOutputSettings.ScaleMode? = nil,
        timeRange: CMTimeRange? = nil,
        optimizeForNetworkUse: Bool = false,
        metadata: [AVMetadataItem] = [],
        drawFrame: sending FrameArtist? = nil,
        progressContinuation: AsyncStream<Float>.Continuation,
        outputURL: URL,
        fileType: AVFileType
    ) async throws {
        precondition(!videoOutputSettings.isEmpty)

        self.progressContinuation = progressContinuation

        let reader = try AVAssetReader(asset: asset)
        if let timeRange {
            reader.timeRange = timeRange
        }
        self.reader = reader

        let writer = try AVAssetWriter(outputURL: outputURL, fileType: fileType)
        writer.shouldOptimizeForNetworkUse = optimizeForNetworkUse
        writer.metadata = metadata
        self.writer = writer

        self.audioMix = audioMix
        self.videoOutputSettings = videoOutputSettings
        self.videoComposition = videoComposition
        let timeRange = if let timeRange {
            timeRange
        } else {
            try await CMTimeRange(start: .zero, duration: asset.load(.duration))
        }
        self.timeRange = timeRange

        if let audioOutputSettings {
            // Filter out disabled tracks to avoid problems encoding spatial audio. Ideally this would
            // preserve track groups and make that all configurable.
            let audioTracks = try await asset.loadTracks(withMediaType: .audio)
                .filterAsync { try await $0.load(.isEnabled) }
            let audioOutputSettings = try await Self.withSourceSampleRate(audioOutputSettings, from: audioTracks)
            self.audioOutputSettings = audioOutputSettings
            // Audio is optional so only validate output settings when it's applicable.
            if !audioTracks.isEmpty {
                try Self.validateAudio(outputSettings: audioOutputSettings, writer: writer)
                let audioOutput = AVAssetReaderAudioMixOutput(
                    audioTracks: audioTracks,
                    audioSettings: Self.audioMixSettings(matching: audioOutputSettings)
                )
                audioOutput.alwaysCopiesSampleData = false
                audioOutput.audioMix = audioMix?.withoutVarispeed()
                guard reader.canAdd(audioOutput) else {
                    throw Error.setupFailure(.cannotAddAudioOutput)
                }
                reader.add(audioOutput)

                let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioOutputSettings)
                audioInput.expectsMediaDataInRealTime = false
                guard writer.canAdd(audioInput) else {
                    throw Error.setupFailure(.cannotAddAudioInput)
                }
                writer.add(audioInput)
                audioLanes = [Lane(output: audioOutput, input: audioInput)]
            }
        } else {
            // A mix changes the sound, which takes decoding it.
            guard audioMix == nil else { throw Error.setupFailure(.audioSettingsInvalid) }
            self.audioOutputSettings = nil
            audioLanes = try await AudioPassthrough.addLanes(from: asset, to: reader, and: writer)
        }

        let videoTracks = try await asset.loadTracks(withMediaType: .video)
            .filterAsync { try await $0.load(.isEnabled) }
        guard !videoTracks.isEmpty else { throw Error.setupFailure(.videoTracksEmpty) }
        try Self.validateVideo(outputSettings: videoOutputSettings, writer: writer)
        let outputSize = Self.size(in: videoOutputSettings)
        if scaleMode == nil {
            Self.warnAboutMismatchedVideoSize(renderSize: videoComposition.renderSize, outputSize: outputSize)
        }
        let videoOutput = AVAssetReaderVideoCompositionOutput(
            videoTracks: videoTracks,
            videoSettings: Self.readerVideoSettings(for: videoComposition)
        )
        videoOutput.alwaysCopiesSampleData = false
        videoOutput.videoComposition = videoComposition
        guard reader.canAdd(videoOutput) else {
            throw Error.setupFailure(.cannotAddVideoOutput)
        }
        reader.add(videoOutput)
        self.videoOutput = videoOutput
        let scaler: FrameScaler? = if let scaleMode, let outputSize, outputSize != videoComposition.renderSize {
            FrameScaler(size: outputSize, mode: scaleMode)
        } else {
            nil
        }
        videoFrames = VideoFrameSource(
            output: videoOutput,
            videoComposition: videoComposition,
            scaler: scaler,
            timeRange: timeRange,
            drawFrame: drawFrame
        )

        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoOutputSettings)
        videoInput.expectsMediaDataInRealTime = false
        guard writer.canAdd(videoInput) else {
            throw Error.setupFailure(.cannotAddVideoInput)
        }
        writer.add(videoInput)
        self.videoInput = videoInput
    }

    func writeSamples(onProgress: (@MainActor @Sendable (Float) -> Void)?) async throws {
        guard let reader, let writer else { throw CancellationError() }
        try Task.checkCancellation()

        // Clear all of these properties otherwise when we get cancelled then we leak a bunch of
        // pixel buffers.
        defer {
            if Task.isCancelled {
                reader.cancelReading()
                writer.cancelWriting()
            }
            self.reader = nil
            self.writer = nil
            audioLanes = []
            videoInput = nil
            videoOutput = nil
            videoFrames = nil
        }

        progressContinuation.yield(0.0)
        await onProgress?(0)

        writer.startWriting()
        writer.startSession(atSourceTime: timeRange.start)
        reader.startReading()

        try Task.checkCancellation()

        startEncodingAudioTracks()
        startEncodingVideoTracks()

        // The reader completes once it's handed over its last frame, which can still have
        // output frames left to fill, so this waits for the inputs instead.
        var reportedProgress: Float = 0
        while !(isAudioFinished && isVideoFinished),
              reader.status == .reading || reader.status == .completed,
              writer.status == .writing
        {
            try await Task.sleep(for: .milliseconds(10))

            // Sample the latest value here so fast exports don't queue a main actor
            // task for every frame. Save 1 for when the writer finishes.
            if let onProgress, latestProgress > reportedProgress, latestProgress < 1 {
                reportedProgress = latestProgress
                await onProgress(reportedProgress)
            }
        }

        // The inputs can finish before the sleep above notices a cancellation, so check again
        // rather than finishing a cancelled export.
        try Task.checkCancellation()

        if let videoFrameError {
            writer.cancelWriting()
            throw videoFrameError
        }
        guard writer.status != .failed else {
            reader.cancelReading()
            throw Error.writeFailure(writer.error)
        }
        guard reader.status != .failed else {
            writer.cancelWriting()
            throw Error.readFailure(reader.error)
        }

        await withCheckedContinuation { continuation in
            writer.finishWriting {
                continuation.resume(returning: ())
            }
        }

        progressContinuation.yield(1.0)
        await onProgress?(1)
    }

    // MARK: - Encoding

    private func startEncodingAudioTracks() {
        for lane in audioLanes {
            lane.input.requestMediaDataWhenReady(on: queue) {
                Task { await self.writeAllReadySamples() }
            }
        }
    }

    private func startEncodingVideoTracks() {
        videoInput?.requestMediaDataWhenReady(on: queue) {
            Task { await self.writeAllReadySamples() }
        }
    }

    private func writeAllReadySamples() {
        for lane in audioLanes where !lane.isFinished {
            lane.isFinished = !writeReadySamples(to: lane.input) {
                lane.output.copyNextSampleBuffer()
            }
            if isAudioFinished { log.debug("Finished encoding audio") }
        }

        if let videoInput, let videoFrames, !isVideoFinished {
            isVideoFinished = !writeReadySamples(to: videoInput) {
                do {
                    return try videoFrames.next()
                } catch {
                    log.error("Failed to make a video frame: \(error)")
                    videoFrameError = error
                    reader?.cancelReading()
                    return nil
                }
            }
            if isVideoFinished { log.debug("Finished encoding video") }
        }
    }

    /// Appends samples until the input is full. False once there are no more to append.
    private func writeReadySamples(
        to input: AVAssetWriterInput,
        from nextSample: () -> CMSampleBuffer?
    ) -> Bool {
        while input.isReadyForMoreMediaData {
            // A pool per sample: this loop can run for many frames before returning to the
            // queue, and whatever the artist autoreleases would otherwise pile up until then.
            let hasMore = autoreleasepool {
                writeNextSample(to: input, from: nextSample)
            }
            guard hasMore else { return false }
        }

        // Everything was appended successfully, return true indicating there's more to do.
        return true
    }

    /// Appends one sample, returning false when there are no more to append.
    private func writeNextSample(
        to input: AVAssetWriterInput,
        from nextSample: () -> CMSampleBuffer?
    ) -> Bool {
        // The reader completes once it's handed over its last frame, and the video frames can
        // still have output frames to fill after that.
        guard reader?.status == .reading || reader?.status == .completed,
              writer?.status == .writing,
              let sampleBuffer = nextSample() else {
            input.markAsFinished()
            return false
        }

        // Only yield progress values for video. Audio is insignificant in comparison.
        if input == videoInput {
            let endTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            let samplePresentationTime = endTime - timeRange.start
            let progress = Float(samplePresentationTime.seconds / timeRange.duration.seconds)
            latestProgress = progress
            progressContinuation.yield(progress)
        }

        guard input.append(sampleBuffer) else {
            log.error("""
                Failed to append sample buffer \(String(describing: sampleBuffer)) to input
                \(input.debugDescription)
            """)
            return false
        }
        return true
    }

    // MARK: Audio mix format

    /// Linear PCM settings for the audio mix output at the writer's sample rate and channel count.
    /// AVFoundation's default behaviour can drop a track partway through a long export, e.g. a
    /// 44.1 kHz track mixed with a 48 kHz one. The writer input also can't change the channel
    /// count on iOS: appending 5.1 PCM to a stereo AAC input fails with -12780 (macOS downmixes
    /// silently), so the reader does the downmix instead.
    private static func audioMixSettings(
        matching outputSettings: [String: any Sendable]
    ) -> [String: any Sendable] {
        var settings: [String: any Sendable] = [AVFormatIDKey: kAudioFormatLinearPCM]
        settings[AVSampleRateKey] = outputSettings[AVSampleRateKey]
        settings[AVNumberOfChannelsKey] = outputSettings[AVNumberOfChannelsKey]
        settings[AVChannelLayoutKey] = outputSettings[AVChannelLayoutKey]
        return settings
    }

    // MARK: Video composition format

    /// 10-bit frames for HLG and PQ compositions and 8-bit otherwise, both video range. With no
    /// settings the format varies: the iOS simulator hands over 8-bit frames that Metal can't
    /// wrap for an HLG composition, and an iPhone hands over 10-bit frames for an SDR
    /// composition of a 10-bit source.
    static func readerVideoSettings(
        for videoComposition: AVVideoComposition
    ) -> [String: any Sendable] {
        let pixelFormat = if videoComposition.isHDR {
            kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
        } else {
            kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        }
        return [
            kCVPixelBufferPixelFormatTypeKey as String: NSNumber(value: pixelFormat),
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: any Sendable](),
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ]
    }

    // MARK: Audio sample rate

    /// Fills in a missing sample rate with the source's. See ``sampleRate(encoding:from:)``.
    private static func withSourceSampleRate(
        _ outputSettings: [String: any Sendable],
        from tracks: [AVAssetTrack]
    ) async throws -> [String: any Sendable] {
        guard !outputSettings.isEmpty,
              outputSettings[AVSampleRateKey] == nil,
              let formatID = (outputSettings[AVFormatIDKey] as? NSNumber)?.uint32Value
        else { return outputSettings }

        var sourceRates: [Float64] = []
        for track in tracks {
            for format in try await track.load(.formatDescriptions) {
                if let rate = format.audioStreamBasicDescription?.mSampleRate, rate > 0 {
                    sourceRates.append(rate)
                }
            }
        }
        guard let rate = sampleRate(encoding: formatID, from: sourceRates) else { return outputSettings }

        var settings = outputSettings
        settings[AVSampleRateKey] = NSNumber(value: rate)
        return settings
    }

    /// The rate the source tracks share, or 44.1 kHz when they differ, lowered to the nearest rate
    /// the format can encode when it can't encode that one, e.g. 48 kHz for a 96 kHz source going
    /// to AAC.
    ///
    /// Mixing a 44.1 kHz track with a 48 kHz one at 48 kHz can silence the 44.1 kHz track partway
    /// through when an audio mix ramps its volume. `AudioMixTests` reproduces it. At 44.1 kHz the
    /// track stays audible.
    static func sampleRate(encoding formatID: AudioFormatID, from sourceRates: [Float64]) -> Float64? {
        guard let firstRate = sourceRates.first else { return nil }
        let sourceRate = sourceRates.allSatisfy { $0 == firstRate } ? firstRate : 44_100
        let encodableRates = encodableSampleRates(formatID)
        guard !encodableRates.isEmpty else { return sourceRate }
        let ratesAtOrBelowSource = encodableRates.compactMap { range -> Float64? in
            range.mMinimum <= sourceRate ? min(range.mMaximum, sourceRate) : nil
        }
        return ratesAtOrBelowSource.max() ?? encodableRates.map(\.mMinimum).min()
    }

    private static func encodableSampleRates(_ formatID: AudioFormatID) -> [AudioValueRange] {
        var formatID = formatID
        let specifierSize = UInt32(MemoryLayout<AudioFormatID>.size)
        let property = kAudioFormatProperty_AvailableEncodeSampleRates
        var size: UInt32 = 0
        guard AudioFormatGetPropertyInfo(property, specifierSize, &formatID, &size) == noErr else { return [] }
        var ranges = [AudioValueRange](
            repeating: AudioValueRange(),
            count: Int(size) / MemoryLayout<AudioValueRange>.size
        )
        guard AudioFormatGetProperty(property, specifierSize, &formatID, &size, &ranges) == noErr else { return [] }
        return ranges
    }

    // MARK: Input validation

    private static func validateAudio(
        outputSettings: [String: any Sendable],
        writer: AVAssetWriter
    ) throws {
        guard !outputSettings.isEmpty else { throw Error.setupFailure(.audioSettingsEmpty) }
        guard writer.canApply(outputSettings: outputSettings, forMediaType: .audio) else {
            throw Error.setupFailure(.audioSettingsInvalid)
        }
        // canApply passes these, but creating the writer input then raises an exception.
        guard outputSettings[AVSampleRateKey] != nil else {
            throw Error.setupFailure(.audioSettingsInvalid)
        }
        let channels = (outputSettings[AVNumberOfChannelsKey] as? NSNumber)?.intValue ?? 0
        if channels > 2, outputSettings[AVChannelLayoutKey] == nil {
            throw Error.setupFailure(.audioSettingsInvalid)
        }
    }

    private static func validateVideo(
        outputSettings: [String: any Sendable],
        writer: AVAssetWriter
    ) throws {
        guard writer.canApply(outputSettings: outputSettings, forMediaType: .video) else {
            throw Error.setupFailure(.videoSettingsInvalid)
        }
    }

    private static func size(in settings: [String: any Sendable]) -> CGSize? {
        guard let width = (settings[AVVideoWidthKey] as? NSNumber)?.intValue,
              let height = (settings[AVVideoHeightKey] as? NSNumber)?.intValue
        else { return nil }

        return CGSize(width: width, height: height)
    }

    private static func warnAboutMismatchedVideoSize(renderSize: CGSize, outputSize: CGSize?) {
        guard let outputSize, renderSize != outputSize else { return }

        let renderWidth = Int(renderSize.width)
        let renderHeight = Int(renderSize.height)
        let outputWidth = Int(outputSize.width)
        let outputHeight = Int(outputSize.height)
        log.warning("Video composition's render size (\(renderWidth)ｘ\(renderHeight)) will be overridden by video output settings (\(outputWidth)ｘ\(outputHeight))")
    }
}

extension AVVideoComposition {
    var isHDR: Bool {
        switch colorTransferFunction {
        case AVVideoTransferFunction_ITU_R_2100_HLG, AVVideoTransferFunction_SMPTE_ST_2084_PQ: true
        default: false
        }
    }
}
