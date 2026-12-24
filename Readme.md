# SJSAssetExportSession

[![0 dependencies!](https://0dependencies.dev/0dependencies.svg)](https://0dependencies.dev)
[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fsamsonjs%2FSJSAssetExportSession%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/samsonjs/SJSAssetExportSession)
[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fsamsonjs%2FSJSAssetExportSession%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/samsonjs/SJSAssetExportSession)

## Overview

`SJSAssetExportSession` is an alternative to [`AVAssetExportSession`][AV] that lets you provide custom audio and video settings, without dropping down into the world of `AVAssetReader` and `AVAssetWriter`. It has similar capabilites to [SDAVAssetExportSession][SDAV] but the API is completely different, the code is written in Swift, and it's ready for the world of strict concurrency.

You shouldn't have to read through [audio settings][] and [video settings][] just to set the bitrate, and setting the frame rate can be tricky, so there's a nicer API that builds these settings dictionaries with some commonly used settings.

[AV]: https://developer.apple.com/documentation/avfoundation/avassetexportsession
[SDAV]: https://github.com/rs/SDAVAssetExportSession
[audio settings]: https://developer.apple.com/documentation/avfoundation/audio_settings
[video settings]: https://developer.apple.com/documentation/avfoundation/video_settings

## Installation

The only way to install this package is with Swift Package Manager (SPM). Please [file a new issue][] or submit a pull-request if you want to use something else.

[file a new issue]: https://github.com/samsonjs/SJSAssetExportSession/issues/new

### Supported Platforms

This package is supported on iOS 17.0+, macOS Sonoma 14.0+, and visionOS 1.3+.

### Xcode

When you're integrating this into an app with Xcode then go to your project's Package Dependencies and enter the URL `https://github.com/samsonjs/SJSAssetExportSession` and then go through the usual flow for adding packages.

### Swift Package Manager (SPM)

When you're integrating this using SPM on its own then add this to the list of dependencies your Package.swift file:

```swift
.package(url: "https://github.com/samsonjs/SJSAssetExportSession.git", .upToNextMajor(from: "0.7.0"))
```

and then add `"SJSAssetExportSession"` to the list of dependencies in your target as well.

## Usage

There are two ways of exporting assets: one using dictionaries for audio and video settings just like with `SDAVAssetExportSession`, and the other using a builder-like API with data structures for commonly used settings.

### The Nice Way

This should be fairly self-explanatory:

```swift
let sourceURL = URL.documentsDirectory.appending(component: "some-video.mov")
let sourceAsset = AVURLAsset(url: sourceURL, options: [
    AVURLAssetPreferPreciseDurationAndTimingKey: true,
])
let destinationURL = URL.temporaryDirectory.appending(component: "shiny-new-video.mp4")
try await ExportSession().export(
    asset: sourceAsset,
    video: .codec(.h264, width: 1280, height: 720),
    to: destinationURL,
    as: .mp4
) { progress in
    print("Export progress: \(progress)")
}
```

Most of the audio and video configuration is optional which is why there are no audio settings specified here. By default you get AAC with 2 channels at the source's sample rate.

### Following Progress

The trailing closure above is the optional `onProgress` callback. It runs on the main actor so you can update a progress bar directly. It receives `0` when writing starts and `1` before a successful export returns. Intermediate updates may be combined. If the export throws or is cancelled, there's no final `1`.

If you're already using `progressStream`, you can keep your code as is. To switch one export to `onProgress`, move the body of your `for await` loop into the closure and remove the observer task and its cleanup. The stream still receives updates when you pass a callback, so using both to update the same UI would duplicate work.

`progressStream` is handy for following several exports with one observer. The stream stays open between exports, so cancel the task when you're done with the session.

```swift
let exporter = ExportSession()
let progressTask = Task {
    for await progress in exporter.progressStream {
        print("Export progress: \(progress)")
    }
}
defer { progressTask.cancel() }

for (sourceURL, destinationURL) in files {
    try await exporter.export(
        asset: AVURLAsset(url: sourceURL),
        video: .codec(.h264, width: 1280, height: 720),
        to: destinationURL,
        as: .mp4
    )
}
```

### All Nice Parameters

Here are all of the parameters you can pass into the nice export method:

```swift
let sourceURL = URL.documentsDirectory.appending(component: "some-video.mov")
let sourceAsset = AVURLAsset(url: sourceURL, options: [
    AVURLAssetPreferPreciseDurationAndTimingKey: true,
])
let destinationURL = URL.temporaryDirectory.appending(component: "shiny-new-video.mp4")
let exporter = ExportSession()

let locationMetadata = AVMutableMetadataItem()
locationMetadata.key = AVMetadataKey.commonKeyLocation.rawValue as NSString
locationMetadata.keySpace = .common
locationMetadata.value = "+48.50176+123.34368/" as NSString
try await exporter.export(
    asset: sourceAsset,
    optimizeForNetworkUse: true,
    metadata: [locationMetadata],
    timeRange: CMTimeRange(start: .zero, duration: .seconds(1)),
    audio: .format(.mp3).channels(1).sampleRate(22_050),
    video: .codec(.h264, width: 1280, height: 720)
        .fps(24)
        .bitrate(1_000_000)
        .color(.sdr),
    to: destinationURL,
    as: .mp4,
    onProgress: { progress in print("Export progress: \(progress)") }
)
```

### The Most Flexible Way

When you need all the control you can get down to the nitty gritty details. This code uses the same settings as the code above with one difference: a composition you pass in is used as is, so nothing scales it for you. `renderSize` only sets the size of the canvas, so a source larger than 1280×720 is cropped unless your layer instructions scale it too:

```swift
let sourceURL = URL.documentsDirectory.appending(component: "some-video.mov")
let sourceAsset = AVURLAsset(url: sourceURL, options: [
    AVURLAssetPreferPreciseDurationAndTimingKey: true,
])
let destinationURL = URL.temporaryDirectory.appending(component: "shiny-new-video.mp4")
let exporter = ExportSession()

let locationMetadata = AVMutableMetadataItem()
locationMetadata.key = AVMetadataKey.commonKeyLocation.rawValue as NSString
locationMetadata.keySpace = .common
locationMetadata.value = "+48.50176+123.34368/" as NSString

let videoComposition = try await AVMutableVideoComposition.videoComposition(withPropertiesOf: sourceAsset)
videoComposition.renderSize = CGSize(width: 1280, height: 720)
videoComposition.sourceTrackIDForFrameTiming = kCMPersistentTrackID_Invalid
videoComposition.frameDuration = CMTime(value: 600 / 24, timescale: 600) // 24 fps
videoComposition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
videoComposition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
videoComposition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
try await exporter.export(
    asset: sourceAsset,
    optimizeForNetworkUse: true,
    metadata: [locationMetadata],
    timeRange: CMTimeRange(start: .zero, duration: .seconds(1)),
    audioOutputSettings: [
        AVFormatIDKey: kAudioFormatMPEGLayer3,
        AVNumberOfChannelsKey: NSNumber(value: 1),
        AVSampleRateKey: NSNumber(value: 22_050),
    ],
    videoOutputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264.rawValue,
        AVVideoCompressionPropertiesKey: [
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            AVVideoAverageBitRateKey: NSNumber(value: 1_000_000),
        ] as [String: any Sendable],
        AVVideoColorPropertiesKey: [
            AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
            AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
            AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
        ],
    ],
    composition: videoComposition,
    to: destinationURL,
    as: .mp4,
    onProgress: { progress in print("Export progress: \(progress)") }
)
```

It's an effective illustration of why the nicer API exists right? But when you need this flexibility then it's available for you.

### Copying Audio As It Is

Pass `nil` for `audioOutputSettings` to copy every audio track across without decoding or encoding it again, while the video is encoded with your settings. Each track keeps its format, channels, sample rate and bitrate, so the spatial audio track an iPhone records next to its stereo track comes along, as do LPCM and surround tracks. Alternate groups, audio fallback associations and the metadata tracks that describe the audio are kept too. The file type has to be able to hold the tracks' formats, and an audio mix can't be used.

```swift
try await exporter.export(
    asset: sourceAsset,
    audioOutputSettings: nil,
    videoOutputSettings: VideoOutputSettings
        .codec(.hevc, width: 1920, height: 1080)
        .settingsDictionary,
    to: destinationURL,
    as: .mp4
)
```

### Mix and Match

`AudioOutputSettings` and `VideoOutputSettings` have a property named `settingsDictionary` and you can use that to bootstrap your own custom settings.

```swift
let sourceURL = URL.documentsDirectory.appending(component: "some-video.mov")
let sourceAsset = AVURLAsset(url: sourceURL, options: [
    AVURLAssetPreferPreciseDurationAndTimingKey: true,
])
let destinationURL = URL.temporaryDirectory.appending(component: "shiny-new-video.mp4")
let exporter = ExportSession()

var audioSettings = AudioOutputSettings.default.settingsDictionary
audioSettings[AVVideoAverageBitRateKey] = 65_536
let videoSettings = VideoOutputSettings
    .codec(.hevc, width: 1280, height: 720)
    .settingsDictionary
try await exporter.export(
    asset: sourceAsset,
    audioOutputSettings: audioSettings,
    videoOutputSettings: videoSettings,
    to: destinationURL,
    as: .mp4,
    onProgress: { progress in print("Export progress: \(progress)") }
)
```

### Scaling

When the output size differs from the source, the whole picture is scaled to fit inside it, keeping the aspect ratio, so a portrait video exported at 1280×720 is pillarboxed. Choose another way with `scaleMode(_:)`: `.fill` covers the output and crops what overflows, and `.stretch` scales each axis to the output size, distorting the picture when the aspect ratio differs.

```swift
try await exporter.export(
    asset: sourceAsset,
    video: .codec(.h264, width: 1080, height: 1080).scaleMode(.fill),
    to: destinationURL,
    as: .mp4
)
```

The raw settings method always fits. With your own composition, the scale mode isn't used; your layer instructions decide what goes where.

### Frame Rate

Exports keep the source's frame timing unless you ask for a rate, so each source frame is written as it comes. Ask for one with `fps(_:)` and every frame is written at exactly that rate: a sparse source like a 2 fps screen recording has frames repeated to fill it, a denser one has frames dropped, and the last frame fills to the end.

```swift
try await exporter.export(
    asset: sourceAsset,
    video: .codec(.h264, width: 1280, height: 720).fps(30),
    to: destinationURL,
    as: .mp4
)
```

With your own composition, the same rule follows AVFoundation's: when `sourceTrackIDForFrameTiming` is `kCMPersistentTrackID_Invalid`, frames are written at the composition's `frameDuration`. A composition from `AVMutableVideoComposition.videoComposition(withPropertiesOf:)` times its frames from the source track, so it keeps the source's timing until you set those two properties. A new `AVMutableVideoComposition()` starts out with `kCMPersistentTrackID_Invalid`, so its `frameDuration` sets the rate.

### Drawing Into Frames

Pass a `drawFrame` closure to draw into each video frame before it's encoded, for things like watermarks and overlays. It's handed a `VideoFrame` with a writable pixel buffer, the frame's presentation time, and the composition's colour properties. It works with both `export` methods.

```swift
let sourceURL = URL.documentsDirectory.appending(component: "some-video.mov")
let sourceAsset = AVURLAsset(url: sourceURL, options: [
    AVURLAssetPreferPreciseDurationAndTimingKey: true,
])
let destinationURL = URL.temporaryDirectory.appending(component: "shiny-new-video.mp4")
let watermark = CIImage(contentsOf: URL.documentsDirectory.appending(component: "watermark.png"))!
let context = CIContext()
let exporter = ExportSession()
try await exporter.export(
    asset: sourceAsset,
    video: .codec(.h264, width: 1280, height: 720),
    drawFrame: { frame in
        let destination = CIRenderDestination(pixelBuffer: frame.pixelBuffer)
        destination.blendKernel = .sourceOver
        try context.startTask(toRender: watermark, to: destination).waitUntilCompleted()
    },
    to: destinationURL,
    as: .mp4
)
```

The pixel buffer is bi-planar YCbCr: 10-bit for HLG and PQ compositions and 8-bit otherwise, IOSurface-backed and Metal-compatible. `drawFrame` is called once per frame, one call at a time, and the frame is encoded as soon as it returns, so finish any GPU work first. Drawing a full frame with Core Image is slow at 4K, so for small overlays it's worth drawing just those pixels, for example with Metal. An error thrown from `drawFrame` stops the export and is rethrown from `export`.

## Benchmarks

The package in [Benchmarks](Benchmarks) measures how much CPU time and memory exports take, on the test fixtures and on a bundle of real iPhone clips. See [Benchmarks/Readme.md](Benchmarks/Readme.md) for running them and comparing a change.

## License

Copyright © 2024-2026 [Sami Samhuri](https://samhuri.net) <sami@samhuri.net>. Released under the terms of the [MIT License][MIT].

[MIT]: https://sjs.mit-license.org
