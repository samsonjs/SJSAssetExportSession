//
//  SJSAssetExportSessionTests.swift
//  SJSAssetExportSessionTests
//
//  Created by Sami Samhuri on 2024-06-29.
//

import AVFoundation
import CoreLocation
import os
import SJSAssetExportSession
import Testing

final class ExportSessionTests: BaseTests {
    @Test func test_sugary_export_720p_h264_24fps() async throws {
        let sourceURL = resourceURL(named: "test-4k-hdr-hevc-30fps.mov")
        let destinationURL = makeTemporaryURL()

        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: sourceURL),
            timeRange: CMTimeRange(start: .zero, duration: .seconds(1)),
            video: .codec(.h264, width: 1280, height: 720)
                .fps(24)
                .bitrate(1_000_000)
                .color(.sdr),
            to: destinationURL.url,
            as: .mp4
        )

        let exportedAsset = AVURLAsset(url: destinationURL.url)
        #expect(try await exportedAsset.load(.duration) == .seconds(1))
        // Audio
        try #require(try await exportedAsset.loadTracks(withMediaType: .audio).count == 1)
        let audioTrack = try #require(await exportedAsset.loadTracks(withMediaType: .audio).first)
        let audioFormat = try #require(await audioTrack.load(.formatDescriptions).first)
        #expect(audioFormat.mediaType == .audio)
        #expect(audioFormat.mediaSubType == .mpeg4AAC)
        #expect(audioFormat.audioChannelLayout?.numberOfChannels == 2)
        #expect(audioFormat.audioStreamBasicDescription?.mSampleRate == 44_100)
        // Video
        try #require(await exportedAsset.loadTracks(withMediaType: .video).count == 1)
        let videoTrack = try #require(await exportedAsset.loadTracks(withMediaType: .video).first)
        #expect(try await videoTrack.load(.naturalSize) == CGSize(width: 1280, height: 720))
        #expect(try await videoTrack.load(.nominalFrameRate) == 24.0)
        let videoFormat = try #require(await videoTrack.load(.formatDescriptions).first)
        #expect(videoFormat.mediaType == .video)
        #expect(videoFormat.mediaSubType == .h264)
        #expect(videoFormat.extensions[.colorPrimaries] == .colorPrimaries(.itu_R_709_2))
        #expect(videoFormat.extensions[.transferFunction] == .transferFunction(.itu_R_709_2))
        #expect(videoFormat.extensions[.yCbCrMatrix] == .yCbCrMatrix(.itu_R_709_2))
    }

    @Test func test_export_720p_h264_24fps() async throws {
        let sourceURL = resourceURL(named: "test-4k-hdr-hevc-30fps.mov")
        let videoComposition = try await makeVideoComposition(
            assetURL: sourceURL,
            size: CGSize(width: 1280, height: 720),
            fps: 24
        )
        let destinationURL = makeTemporaryURL()

        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: sourceURL),
            timeRange: CMTimeRange(start: .zero, duration: .seconds(1)),
            audioOutputSettings: AudioOutputSettings.default.settingsDictionary,
            videoOutputSettings: VideoOutputSettings.codec(.h264, width: 1280, height: 720)
                .fps(24)
                .bitrate(1_000_000)
                .color(.sdr)
                .settingsDictionary,
            composition: videoComposition,
            to: destinationURL.url,
            as: .mp4
        )

        let exportedAsset = AVURLAsset(url: destinationURL.url)
        #expect(try await exportedAsset.load(.duration) == .seconds(1))
        // Audio
        try #require(try await exportedAsset.loadTracks(withMediaType: .audio).count == 1)
        let audioTrack = try #require(await exportedAsset.loadTracks(withMediaType: .audio).first)
        let audioFormat = try #require(await audioTrack.load(.formatDescriptions).first)
        #expect(audioFormat.mediaType == .audio)
        #expect(audioFormat.mediaSubType == .mpeg4AAC)
        #expect(audioFormat.audioChannelLayout?.numberOfChannels == 2)
        #expect(audioFormat.audioStreamBasicDescription?.mSampleRate == 44_100)
        // Video
        try #require(await exportedAsset.loadTracks(withMediaType: .video).count == 1)
        let videoTrack = try #require(await exportedAsset.loadTracks(withMediaType: .video).first)
        #expect(try await videoTrack.load(.naturalSize) == CGSize(width: 1280, height: 720))
        #expect(try await videoTrack.load(.nominalFrameRate) == 24.0)
        let dataRate = try await videoTrack.load(.estimatedDataRate)
        #expect((900_000 ... 1_130_000).contains(dataRate))
        let videoFormat = try #require(await videoTrack.load(.formatDescriptions).first)
        #expect(videoFormat.mediaType == .video)
        #expect(videoFormat.mediaSubType == .h264)
        #expect(videoFormat.extensions[.colorPrimaries] == .colorPrimaries(.itu_R_709_2))
        #expect(videoFormat.extensions[.transferFunction] == .transferFunction(.itu_R_709_2))
        #expect(videoFormat.extensions[.yCbCrMatrix] == .yCbCrMatrix(.itu_R_709_2))
    }

    @Test func test_export_default_time_range() async throws {
        let sourceURL = resourceURL(named: "test-720p-h264-24fps.mov")
        let destinationURL = makeTemporaryURL()

        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: sourceURL),
            video: .codec(.h264, size: CGSize(width: 1280, height: 720)),
            to: destinationURL.url,
            as: .mov
        )

        let exportedAsset = AVURLAsset(url: destinationURL.url)
        #expect(try await exportedAsset.load(.duration) == .seconds(1))
    }

    @Test func test_export_default_composition_with_size() async throws {
        let sourceURL = resourceURL(named: "test-720p-h264-24fps.mov")
        let size = CGSize(width: 640, height: 360)
        let destinationURL = makeTemporaryURL()

        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: sourceURL),
            audioOutputSettings: AudioOutputSettings.default.settingsDictionary,
            videoOutputSettings: VideoOutputSettings.codec(.h264, size: size).settingsDictionary,
            to: destinationURL.url,
            as: .mov
        )

        let exportedAsset = AVURLAsset(url: destinationURL.url)
        let videoTrack = try #require(try await exportedAsset.loadTracks(withMediaType: .video).first)
        #expect(try await videoTrack.load(.naturalSize) == size)
    }

    @Test func test_export_default_composition_without_size() async throws {
        let sourceURL = resourceURL(named: "test-720p-h264-24fps.mov")
        let destinationURL = makeTemporaryURL()

        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: sourceURL),
            audioOutputSettings: AudioOutputSettings.default.settingsDictionary,
            videoOutputSettings: [AVVideoCodecKey: AVVideoCodecType.h264.rawValue],
            to: destinationURL.url,
            as: .mov
        )

        let exportedAsset = AVURLAsset(url: destinationURL.url)
        let exportedTrack = try #require(try await exportedAsset.loadTracks(withMediaType: .video).first)
        #expect(try await exportedTrack.load(.naturalSize) == CGSize(width: 1280, height: 720))
    }

    // The test video is 320×180, blue with white strips down the left and right 40 points.

    @Test func test_sugary_export_scales_frames_to_a_smaller_size() async throws {
        let video = try await TestVideo.make(whiteEdges: true)

        let frame = try await exportFrame(of: video, video: .codec(.h264, width: 160, height: 90))

        #expect(frame.colour(at: CGPoint(x: 10, y: 45)) == .white)
        #expect(frame.colour(at: CGPoint(x: 80, y: 45)) == .blue)
        #expect(frame.colour(at: CGPoint(x: 150, y: 45)) == .white)
    }

    @Test func test_export_default_composition_scales_frames_to_a_smaller_size() async throws {
        let video = try await TestVideo.make(whiteEdges: true)
        let destinationURL = makeTemporaryURL()

        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: video.url.url),
            audioOutputSettings: [:],
            videoOutputSettings: VideoOutputSettings.codec(.h264, width: 160, height: 90).settingsDictionary,
            to: destinationURL.url,
            as: .mp4
        )

        let frame = try await DecodedFrame.at(CMTime(value: 5, timescale: 30), in: destinationURL.url)
        #expect(frame.colour(at: CGPoint(x: 10, y: 45)) == .white)
        #expect(frame.colour(at: CGPoint(x: 80, y: 45)) == .blue)
        #expect(frame.colour(at: CGPoint(x: 150, y: 45)) == .white)
    }

    @Test func test_scale_mode_fit_letterboxes() async throws {
        let video = try await TestVideo.make(whiteEdges: true)

        let frame = try await exportFrame(of: video, video: .codec(.h264, width: 180, height: 180).scaleMode(.fit))

        // Scaled to 180×102, with bars above and below.
        #expect(frame.colour(at: CGPoint(x: 90, y: 15)) == .black)
        #expect(frame.colour(at: CGPoint(x: 10, y: 90)) == .white)
        #expect(frame.colour(at: CGPoint(x: 90, y: 90)) == .blue)
        #expect(frame.colour(at: CGPoint(x: 170, y: 90)) == .white)
        #expect(frame.colour(at: CGPoint(x: 90, y: 165)) == .black)
    }

    @Test func test_scale_mode_fit_pillarboxes_portrait_video() async throws {
        let video = try await TestVideo.make(whiteEdges: true, portrait: true)

        let frame = try await exportFrame(of: video, video: .codec(.h264, width: 320, height: 180).scaleMode(.fit))

        // Upright it's 180×320 with the white strips across the top and bottom, scaled to 102×180
        // with bars either side.
        #expect(frame.colour(at: CGPoint(x: 40, y: 90)) == .black)
        #expect(frame.colour(at: CGPoint(x: 160, y: 10)) == .white)
        #expect(frame.colour(at: CGPoint(x: 160, y: 90)) == .blue)
        #expect(frame.colour(at: CGPoint(x: 160, y: 170)) == .white)
        #expect(frame.colour(at: CGPoint(x: 280, y: 90)) == .black)
    }

    @Test func test_scale_mode_fill_crops_the_overflow() async throws {
        let video = try await TestVideo.make(whiteEdges: true)

        let frame = try await exportFrame(of: video, video: .codec(.h264, width: 180, height: 180).scaleMode(.fill))

        // The middle 180 points of the source, so both white strips are cut off.
        #expect(frame.colour(at: CGPoint(x: 10, y: 90)) == .blue)
        #expect(frame.colour(at: CGPoint(x: 90, y: 5)) == .blue)
        #expect(frame.colour(at: CGPoint(x: 90, y: 175)) == .blue)
        #expect(frame.colour(at: CGPoint(x: 170, y: 90)) == .blue)
    }

    @Test func test_scale_mode_stretch_squashes() async throws {
        let video = try await TestVideo.make(whiteEdges: true)

        let frame = try await exportFrame(of: video, video: .codec(.h264, width: 180, height: 180).scaleMode(.stretch))

        // Squashed horizontally to fill the frame, no bars.
        #expect(frame.colour(at: CGPoint(x: 10, y: 90)) == .white)
        #expect(frame.colour(at: CGPoint(x: 90, y: 5)) == .blue)
        #expect(frame.colour(at: CGPoint(x: 90, y: 175)) == .blue)
        #expect(frame.colour(at: CGPoint(x: 170, y: 90)) == .white)
    }

    @Test func test_export_x264_60fps() async throws {
        let sourceURL = resourceURL(named: "test-x264-1080p-h264-60fps.mp4")
        let destinationURL = makeTemporaryURL()

        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: sourceURL),
            video: .codec(.h264, width: 1920, height: 1080)
                .bitrate(2_500_000)
                .fps(30),
            to: destinationURL.url,
            as: .mp4
        )

        let exportedAsset = AVURLAsset(url: destinationURL.url)
        let videoTrack = try #require(await exportedAsset.loadTracks(withMediaType: .video).first)
        let naturalSize = try await videoTrack.load(.naturalSize)
        #expect(naturalSize == CGSize(width: 1920, height: 1080))
        let fps = try await videoTrack.load(.nominalFrameRate)
        #expect(Int(fps.rounded()) == 30)
        let videoFormat = try #require(await videoTrack.load(.formatDescriptions).first)
        #expect(videoFormat.mediaType == .video)
        #expect(videoFormat.mediaSubType == .h264)
        #expect(videoFormat.extensions[.colorPrimaries] == .colorPrimaries(.itu_R_709_2))
        #expect(videoFormat.extensions[.transferFunction] == .transferFunction(.itu_R_709_2))
        #expect(videoFormat.extensions[.yCbCrMatrix] == .yCbCrMatrix(.itu_R_709_2))
    }

    @Test(.timeLimit(.minutes(1))) func test_export_progress() async throws {
        let sourceURL = resourceURL(named: "test-720p-h264-24fps.mov")
        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: sourceURL),
            video: .codec(.h264, width: 1280, height: 720),
            to: makeTemporaryURL().url,
            as: .mov
        )

        // The export can finish before the observer starts reading.
        var values: [Float] = []
        for await progress in subject.progressStream {
            values.append(progress)
            if progress == 1 { break }
        }
        #expect(values.first == 0)
        #expect(values.contains { $0 > 0 && $0 < 1 })
        #expect(values.last == 1)
    }

    @Test(.timeLimit(.minutes(1))) @MainActor
    func test_progress_callback_is_per_export_and_the_stream_receives_both_exports() async throws {
        struct DrawError: Error {}
        let video = try await TestVideo.make(fps: 4, frameCount: 4)
        let subject = ExportSession()
        let destination = makeTemporaryURL()
        var failed: [Float] = []
        await #expect(throws: DrawError.self) {
            try await subject.export(
                asset: self.makeAsset(url: video.url.url),
                audioOutputSettings: [:],
                videoOutputSettings: VideoOutputSettings.codec(.h264, size: TestVideo.size).settingsDictionary,
                drawFrame: { _ in throw DrawError() },
                to: destination.url,
                as: .mp4,
                onProgress: { failed.append($0) }
            )
        }

        let retry = makeTemporaryURL(function: #function + "-retry")
        var succeeded: [Float] = []
        try await subject.export(
            asset: makeAsset(url: video.url.url),
            video: .codec(.h264, size: TestVideo.size),
            to: retry.url,
            as: .mp4
        ) { progress in
            MainActor.assertIsolated()
            succeeded.append(progress)
        }

        #expect(failed == [0])
        #expect(succeeded.first == 0)
        #expect(succeeded.contains { $0 > 0 && $0 < 1 })
        #expect(succeeded.last == 1)
        #expect(succeeded == succeeded.sorted())

        // Both exports start at zero. The successful one adds four frame timestamps
        // starting at zero, even if the callback combines intermediate updates.
        var streamed: [Float] = []
        for await value in subject.progressStream {
            streamed.append(value)
            if value == 1 { break }
        }
        #expect(streamed == [0, 0, 0, 0.25, 0.5, 0.75, 1])
    }

    /// The progress task used to keep the writer alive after an error or cancellation.
    /// Signal from deinit so the test can wait for the last reference to go away.
    private final class FrameError: Error {
        private let released: AsyncStream<Void>.Continuation

        init(_ released: AsyncStream<Void>.Continuation) {
            self.released = released
        }

        deinit {
            released.yield()
        }
    }

    @Test(.timeLimit(.minutes(1))) func test_export_releases_frame_error_and_can_report_progress_again() async throws {
        let video = try await TestVideo.make(frameCount: 3)
        let destination = makeTemporaryURL()
        let subject = ExportSession()
        let (released, continuation) = AsyncStream<Void>.makeStream()
        await #expect(throws: FrameError.self) {
            try await subject.export(
                asset: self.makeAsset(url: video.url.url),
                video: .codec(.h264, size: TestVideo.size),
                drawFrame: { _ in throw FrameError(continuation) },
                to: destination.url,
                as: .mp4
            )
        }
        var releases = released.makeAsyncIterator()
        try #require(await releases.next() != nil, "The export retained the thrown error")

        // The first draw failed before any frame was written. Only the initial zero
        // should precede the next export's progress on the same stream.
        var progress = subject.progressStream.makeAsyncIterator()
        #expect(await progress.next() == 0)
        let retry = makeTemporaryURL(function: #function + "-retry")
        try await subject.export(
            asset: makeAsset(url: video.url.url),
            audioOutputSettings: [:],
            videoOutputSettings: VideoOutputSettings.codec(.h264, size: TestVideo.size).settingsDictionary,
            to: retry.url,
            as: .mp4
        )
        #expect(await progress.next() == 0)
        while let value = await progress.next() {
            if value == 1 { return }
        }
        Issue.record("Progress ended before the retry reached 1")
    }

    @Test(.timeLimit(.minutes(1))) func test_cancellation_before_writing_releases_draw_frame() async throws {
        let video = try await TestVideo.make(frameCount: 3)
        let destination = makeTemporaryURL()
        let subject = ExportSession()
        let (released, continuation) = AsyncStream<Void>.makeStream()
        let task = Task {
            // Cancel before calling export so we never race the first frame.
            withUnsafeCurrentTask { $0?.cancel() }
            try await subject.export(
                asset: AVURLAsset(url: video.url.url),
                audioOutputSettings: [:],
                videoOutputSettings: VideoOutputSettings.codec(.h264, size: TestVideo.size).settingsDictionary,
                drawFrame: { [error = FrameError(continuation)] _ in throw error },
                to: destination.url,
                as: .mp4
            )
        }
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
        var releases = released.makeAsyncIterator()
        #expect(await releases.next() != nil, "The cancelled export retained the drawFrame callback")
    }

    @Test func test_export_works_with_no_audio() async throws {
        let sourceURL = resourceURL(named: "test-no-audio.mp4")
        let videoComposition = try await makeVideoComposition(assetURL: sourceURL)

        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: sourceURL),
            audioOutputSettings: [:], // Ensure that empty audio settings don't matter w/ no track
            videoOutputSettings: VideoOutputSettings
                .codec(.h264, size: videoComposition.renderSize).settingsDictionary,
            composition: videoComposition,
            to: makeTemporaryURL().url,
            as: .mov
        )
    }

    @Test func test_export_throws_with_empty_audio_settings() async throws {
        try await #require(throws: ExportSession.Error.setupFailure(.audioSettingsEmpty)) {
            let sourceURL = self.resourceURL(named: "test-720p-h264-24fps.mov")
            let videoComposition = try await self.makeVideoComposition(assetURL: sourceURL)

            let subject = ExportSession()
            try await subject.export(
                asset: self.makeAsset(url: sourceURL),
                audioOutputSettings: [:], // Here it matters because there's an audio track
                videoOutputSettings: VideoOutputSettings
                    .codec(.h264, size:  videoComposition.renderSize).settingsDictionary,
                composition: videoComposition,
                to: self.makeTemporaryURL().url,
                as: .mov
            )
        }
    }

    @Test func test_export_throws_with_invalid_audio_settings() async throws {
        try await #require(throws: ExportSession.Error.setupFailure(.audioSettingsInvalid)) {
            let sourceURL = self.resourceURL(named: "test-720p-h264-24fps.mov")

            let subject = ExportSession()
            try await subject.export(
                asset: self.makeAsset(url: sourceURL),
                audioOutputSettings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVNumberOfChannelsKey: NSNumber(value: -1), // invalid number of channels
                ],
                videoOutputSettings: VideoOutputSettings
                    .codec(.h264, size: CGSize(width: 1280, height: 720)).settingsDictionary,
                to: self.makeTemporaryURL().url,
                as: .mov
            )
        }
    }

    @Test func test_export_throws_with_invalid_video_settings() async throws {
        try await #require(throws: ExportSession.Error.setupFailure(.videoSettingsInvalid)) {
            let sourceURL = self.resourceURL(named: "test-720p-h264-24fps.mov")
            let size = CGSize(width: 1280, height: 720)

            let subject = ExportSession()
            try await subject.export(
                asset: self.makeAsset(url: sourceURL),
                audioOutputSettings: AudioOutputSettings.default.settingsDictionary,
                videoOutputSettings: [
                    // missing codec
                    AVVideoWidthKey: NSNumber(value: Int(size.width)),
                    AVVideoHeightKey: NSNumber(value: Int(size.height)),
                ],
                composition: nil,
                to: self.makeTemporaryURL().url,
                as: .mov
            )
        }
    }

    @Test func test_export_throws_with_no_video_track() async throws {
        try await #require(throws: ExportSession.Error.setupFailure(.videoTracksEmpty)) {
            let sourceURL = self.resourceURL(named: "test-no-video.m4a")
            let subject = ExportSession()
            try await subject.export(
                asset: self.makeAsset(url: sourceURL),
                video: .codec(.h264, width: 1280, height: 720),
                to: self.makeTemporaryURL().url,
                as: .mov
            )
        }
    }

    @Test @MainActor func test_export_cancellation() async throws {
        let sourceURL = resourceURL(named: "test-720p-h264-24fps.mov")
        let destinationURL💥 = makeTemporaryURL()
        // Hold the first frame until the task is cancelled so the export can't finish first, no
        // matter how slowly this test gets scheduled.
        let (firstFrameStarted, firstFrameContinuation) = AsyncStream<Void>.makeStream()
        let taskCancelled = DispatchSemaphore(value: 0)
        let isFirstFrame = OSAllocatedUnfairLock(initialState: true)
        let subject = ExportSession()
        var progress: [Float] = []
        let task = Task {
            let sourceAsset = AVURLAsset(url: sourceURL, options: [
                AVURLAssetPreferPreciseDurationAndTimingKey: true,
            ])
            try await subject.export(
                asset: sourceAsset,
                video: .codec(.h264, width: 1280, height: 720),
                drawFrame: { _ in
                    let isFirst = isFirstFrame.withLock { isFirst in
                        defer { isFirst = false }
                        return isFirst
                    }
                    if isFirst {
                        firstFrameContinuation.yield()
                        taskCancelled.wait()
                    }
                },
                to: destinationURL💥.url,
                as: .mov,
                onProgress: { progress.append($0) }
            )
        }
        for await _ in firstFrameStarted {
            break
        }
        task.cancel()
        taskCancelled.signal()
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
        #expect(progress.first == 0)
        #expect(!progress.contains(1))
    }

    @Test func test_writing_metadata() async throws {
        let sourceURL = resourceURL(named: "test-720p-h264-24fps.mov")
        let destinationURL = makeTemporaryURL()
        let locationMetadata = AVMutableMetadataItem()
        locationMetadata.key = AVMetadataKey.commonKeyLocation.rawValue as NSString
        locationMetadata.keySpace = .common
        locationMetadata.value = "+48.50176+123.34368/" as NSString

        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: sourceURL),
            metadata: [locationMetadata],
            video: .codec(.h264, size: CGSize(width: 1280, height: 720)),
            to: destinationURL.url,
            as: .mov
        )

        let exportedAsset = AVURLAsset(url: destinationURL.url)
        let exportedMetadata = try await exportedAsset.load(.metadata)
        print(exportedMetadata)
        #expect(exportedMetadata.count == 1)
        let metadataValue = try await exportedMetadata.first(where: { item in
            item.key as! String == AVMetadataKey.quickTimeMetadataKeyLocationISO6709.rawValue
        })?.load(.value) as? NSString
        #expect(metadataValue == "+48.50176+123.34368/")

        let exportedCommonMetadata = try await exportedAsset.load(.commonMetadata)
        print(exportedCommonMetadata)
        #expect(exportedCommonMetadata.count == 1)
        let commonMetadataValue = try await exportedCommonMetadata.first(where: { item in
            item.commonKey == .commonKeyLocation
        })?.load(.value) as? NSString
        #expect(commonMetadataValue == "+48.50176+123.34368/")
    }

    @Test func test_downmixes_surround_audio_to_stereo() async throws {
        let sourceURL = resourceURL(named: "test-5.1-audio.mp4")
        let destinationURL = makeTemporaryURL()

        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: sourceURL),
            video: .codec(.h264, size: CGSize(width: 64, height: 64)),
            to: destinationURL.url,
            as: .mp4
        )

        let exportedAsset = AVURLAsset(url: destinationURL.url)
        let audioTrack = try #require(await exportedAsset.loadTracks(withMediaType: .audio).first)
        let audioFormat = try #require(await audioTrack.load(.formatDescriptions).first)
        #expect(audioFormat.mediaSubType == .mpeg4AAC)
        #expect(audioFormat.audioStreamBasicDescription?.mChannelsPerFrame == 2)
        #expect(audioFormat.audioStreamBasicDescription?.mSampleRate == 48_000)
    }

    @Test func test_keeps_surround_audio_when_the_output_asks_for_it() async throws {
        let sourceURL = resourceURL(named: "test-5.1-audio.mp4")
        let destinationURL = makeTemporaryURL()

        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: sourceURL),
            audio: .format(.aac).channels(6).sampleRate(48_000),
            video: .codec(.h264, size: CGSize(width: 64, height: 64)),
            to: destinationURL.url,
            as: .mp4
        )

        let exportedAsset = AVURLAsset(url: destinationURL.url)
        let audioTrack = try #require(await exportedAsset.loadTracks(withMediaType: .audio).first)
        let audioFormat = try #require(await audioTrack.load(.formatDescriptions).first)
        #expect(audioFormat.mediaSubType == .mpeg4AAC)
        #expect(audioFormat.audioStreamBasicDescription?.mChannelsPerFrame == 6)
        #expect(audioFormat.audioStreamBasicDescription?.mSampleRate == 48_000)
        #expect(audioFormat.audioChannelLayout?.tag == kAudioChannelLayoutTag_AAC_5_1)
    }

    @Test func test_downmixes_surround_audio_to_mono() async throws {
        let sourceURL = resourceURL(named: "test-5.1-audio.mp4")
        let destinationURL = makeTemporaryURL()

        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: sourceURL),
            audio: .format(.aac).channels(1).sampleRate(48_000),
            video: .codec(.h264, size: CGSize(width: 64, height: 64)),
            to: destinationURL.url,
            as: .mp4
        )

        let exportedAsset = AVURLAsset(url: destinationURL.url)
        let audioTrack = try #require(await exportedAsset.loadTracks(withMediaType: .audio).first)
        let audioFormat = try #require(await audioTrack.load(.formatDescriptions).first)
        #expect(audioFormat.audioStreamBasicDescription?.mChannelsPerFrame == 1)
    }

    @Test func test_format_without_a_sample_rate_matches_the_source() async throws {
        let sourceURL = resourceURL(named: "test-5.1-audio.mp4")
        let destinationURL = makeTemporaryURL()

        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: sourceURL),
            audio: .format(.aac),
            video: .codec(.h264, size: CGSize(width: 64, height: 64)),
            to: destinationURL.url,
            as: .mp4
        )

        let exportedAsset = AVURLAsset(url: destinationURL.url)
        let audioTrack = try #require(await exportedAsset.loadTracks(withMediaType: .audio).first)
        let audioFormat = try #require(await audioTrack.load(.formatDescriptions).first)
        #expect(audioFormat.audioStreamBasicDescription?.mSampleRate == 48_000)
    }

    @Test func test_raw_audio_settings_without_a_sample_rate_match_the_source() async throws {
        let sourceURL = resourceURL(named: "test-5.1-audio.mp4")
        let destinationURL = makeTemporaryURL()

        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: sourceURL),
            audioOutputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVNumberOfChannelsKey: NSNumber(value: 2),
            ],
            videoOutputSettings: VideoOutputSettings
                .codec(.h264, size: CGSize(width: 64, height: 64)).settingsDictionary,
            to: destinationURL.url,
            as: .mp4
        )

        let exportedAsset = AVURLAsset(url: destinationURL.url)
        let audioTrack = try #require(await exportedAsset.loadTracks(withMediaType: .audio).first)
        let audioFormat = try #require(await audioTrack.load(.formatDescriptions).first)
        #expect(audioFormat.audioStreamBasicDescription?.mSampleRate == 48_000)
    }

    @Test func test_mixed_source_sample_rates_export_at_44_1_khz() async throws {
        let videoSource = AVURLAsset(url: resourceURL(named: "test-720p-h264-24fps.mov"))
        let surroundSource = AVURLAsset(url: resourceURL(named: "test-5.1-audio.mp4"))
        let timeRange = CMTimeRange(start: .zero, duration: .seconds(1))
        let composition = AVMutableComposition()
        let sourceTracks = try await [
            #require(videoSource.loadTracks(withMediaType: .video).first),
            #require(videoSource.loadTracks(withMediaType: .audio).first), // 44.1 kHz
            #require(surroundSource.loadTracks(withMediaType: .audio).first), // 48 kHz
        ]
        for sourceTrack in sourceTracks {
            let track = try #require(composition.addMutableTrack(
                withMediaType: sourceTrack.mediaType,
                preferredTrackID: kCMPersistentTrackID_Invalid
            ))
            try track.insertTimeRange(timeRange, of: sourceTrack, at: .zero)
        }
        let destinationURL = makeTemporaryURL()

        let subject = ExportSession()
        try await subject.export(
            asset: composition,
            video: .codec(.h264, width: 160, height: 90),
            to: destinationURL.url,
            as: .mp4
        )

        let exportedAsset = AVURLAsset(url: destinationURL.url)
        let audioTrack = try #require(await exportedAsset.loadTracks(withMediaType: .audio).first)
        let audioFormat = try #require(await audioTrack.load(.formatDescriptions).first)
        #expect(audioFormat.audioStreamBasicDescription?.mSampleRate == 44_100)
    }

    @Test func test_export_throws_for_surround_settings_without_a_layout() async throws {
        try await #require(throws: ExportSession.Error.setupFailure(.audioSettingsInvalid)) {
            let sourceURL = self.resourceURL(named: "test-5.1-audio.mp4")

            let subject = ExportSession()
            try await subject.export(
                asset: self.makeAsset(url: sourceURL),
                audioOutputSettings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVNumberOfChannelsKey: NSNumber(value: 6),
                ],
                videoOutputSettings: VideoOutputSettings
                    .codec(.h264, size: CGSize(width: 64, height: 64)).settingsDictionary,
                to: self.makeTemporaryURL().url,
                as: .mp4
            )
        }
    }

    @Test func test_works_with_spatial_audio_track() async throws {
        let sourceURL = resourceURL(named: "test-spatial-audio.mov")
        let destinationURL = makeTemporaryURL()

        let subject = ExportSession()
        try await subject.export(
            asset: makeAsset(url: sourceURL),
            video: .codec(.h264, size: CGSize(width: 720, height: 1280)),
            to: destinationURL.url,
            as: .mp4
        )

        let exportedAsset = AVURLAsset(url: destinationURL.url)
        let audioTracks = try await exportedAsset.loadTracks(withMediaType: .audio)
        #expect(audioTracks.count == 1)
    }

    private func exportFrame(of video: TestVideo, video settings: VideoOutputSettings) async throws -> DecodedFrame {
        let destinationURL = makeTemporaryURL(function: "\(UUID())")
        let subject = ExportSession()
        try await subject.export(asset: makeAsset(url: video.url.url), video: settings, to: destinationURL.url, as: .mp4)
        return try await DecodedFrame.at(CMTime(value: 5, timescale: 30), in: destinationURL.url)
    }
}
