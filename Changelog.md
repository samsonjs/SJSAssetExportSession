# Changelog

## [Unreleased]

### Added
- `SetupFailureReason.h264HdrIncompatible` — the reason an H.264 export with `.color(.hdr)` throws; its description names the constraint instead of the generic invalid-settings message.
- Both export methods have new overloads with an `onProgress` closure. It runs on the main actor for a single export. The original overloads and `progressStream` remain available.

### Changed
- An export that doesn't set a colour now lets the codec decide: HEVC keeps the source's colour and exports an HDR source as HEVC Main 10, while H.264 writes SDR, tone-mapping HDR sources to BT.709 and keeping the declared colour of SDR sources, wide-gamut included. The colour comes from the enabled tracks that have media in the exported time range — composition segments and plain-track segments alike — and an HDR segment decides when a range spans both kinds, so the output doesn't depend on segment order.
- `.color(.hdr)` with H.264 now throws `setupFailure(.h264HdrIncompatible)` — H.264 encodes 8-bit and can't carry HDR — and the settings-dictionary overload remains the escape hatch. With HEVC it keeps an HDR source's own transfer function, so a PQ source exports as PQ instead of HLG, and fills the source's undeclared colour parts from the BT.2020/HLG defaults, as AVFoundation requires all three colour keys.

### Fixed
- Fixed failed and cancelled exports keeping the sample writer alive. This could retain an error thrown by `drawFrame` or, when cancelled before writing, the callback and everything it captured.
- Fixed exports never finishing for a short cut of slo-mo audio. Photos hands over a slo-mo video with an audio mix that sets `.varispeed`, and exporting a cut of a second or less from the slowed part with that mix hung without returning or throwing. A mix's `.varispeed` is now ignored and AVFoundation's default time pitch algorithm is used for that track, so every export of time-scaled audio with such a mix sounds different than before, not only the short cuts.

[Unreleased]: https://git.samhuri.net/sjs/SJSAssetExportSession/compare/0.7.0...HEAD

## [0.7.0] - 2026-11-27

### Added
- Passing `nil` for `audioOutputSettings` copies every audio track without decoding it, as `AVAssetWriterInput` does with `nil` settings, so the output keeps each track's format, channels, sample rate and bitrate. Disabled tracks are copied too, such as the spatial audio (APAC) track iPhones record beside a stereo AAC one. Tracks keep whether they're enabled and their language. Tracks the source groups as alternates, or links with an audio fallback association, are grouped as alternates in the output, and the association is kept. Timed metadata tracks that describe a copied audio track, such as the `com.apple.quicktime.cinematic-audio` track iPhones write for their spatial audio track, are copied with it. An audio mix can't be used with it and throws `setupFailure(.audioSettingsInvalid)`.

### Changed
- Exports at a size other than the source's now scale frames on the GPU with Metal Performance Shaders' Lanczos filter instead of vImage on the CPU, and fall back to vImage where Metal isn't available or for any frame the GPU fails to scale, as it does while an iOS app is in the background. A fallback logs a warning the first time, and the export logs how many frames fell back when it finishes. Exporting 4K HDR video to 1080p takes 75 to 90% less CPU time and 50 to 85% less memory. The output looks the same but isn't bit-identical: both paths now use vImage's default Lanczos resampling kernel rather than its high-quality mode.
- Audio is exported at the source's sample rate by default instead of 44.1 kHz. `AudioOutputSettings.default`, `AudioOutputSettings.format(_:)` and raw audio settings without `AVSampleRateKey` use the sample rate of the source's audio tracks, lowered to the nearest rate the format can encode when it can't encode that one, e.g. 48 kHz for a 96 kHz source going to AAC. Sources whose audio tracks have different sample rates still export at 44.1 kHz. Use `.sampleRate(_:)` or `AVSampleRateKey` for a fixed rate.

### Fixed
- Fixed exports crashing when the audio settings have no sample rate, such as `audio: .format(.aac)` without `.sampleRate(_:)` or raw audio settings without `AVSampleRateKey`. They now use the source's sample rate.

[0.7.0]: https://git.samhuri.net/sjs/SJSAssetExportSession/compare/0.6.0...0.7.0

## [0.6.0] - 2026-11-15

### Added
- `VideoOutputSettings.scaleMode(_:)` chooses how the source is scaled when the output size differs: `.fit` (the default) pillarboxes or letterboxes, `.fill` crops the overflow, and `.stretch` distorts.

### Fixed
- Fixed exports at a size other than the source's cropping the frame instead of scaling it, when the export builds its own composition. Asking for 1280×720 from a 1920×1080 video gave the top-left 1280×720 of each frame. Frames are now scaled with vImage's high-quality resampling.

[0.6.0]: https://git.samhuri.net/sjs/SJSAssetExportSession/compare/0.5.2...0.6.0

## [0.5.2] - 2026-10-16

### Fixed
- Fixed exports with more than two audio channels crashing. `AudioOutputSettings` now includes the AAC channel layout for 3 to 8 channels, which the writer input requires, and the reader mixes to the same layout. Raw audio settings with more than two channels and no `AVChannelLayoutKey` now throw `setupFailure(.audioSettingsInvalid)` instead of raising an exception.

[0.5.2]: https://git.samhuri.net/sjs/SJSAssetExportSession/compare/0.5.1...0.5.2

## [0.5.1] - 2026-10-07

### Fixed
- Fixed a cancelled export finishing successfully when the task is cancelled just as the last samples are written. It now throws `CancellationError`.

[0.5.1]: https://git.samhuri.net/sjs/SJSAssetExportSession/compare/0.5.0...0.5.1

## [0.5.0] - 2026-10-07

### Added
- `drawFrame:` on both `export` methods takes a `FrameArtist` closure that draws into each video frame in place before it's encoded, for overlays and watermarks drawn with Metal or Core Image. Each `VideoFrame` carries the composition's colour primaries, transfer function and YCbCr matrix.

### Changed
- Exports now get exactly the frame rate their composition asks for. When a composition's `sourceTrackIDForFrameTiming` is `kCMPersistentTrackID_Invalid`, as `VideoOutputSettings.fps(_:)` sets it and as a new `AVMutableVideoComposition` starts out, frames are written at its `frameDuration`, repeating or dropping source frames as needed, and the last source frame fills to the end. Previously a 2 fps screen recording exported with `.fps(30)` came out at 2 fps.
- Video is now read from the composition as 10-bit frames when its transfer function is HLG or PQ and 8-bit otherwise, IOSurface-backed and Metal-compatible, instead of in a format that varied by platform and source.

### Fixed
- Fixed HEVC exports with `.color(.hdr)` coming out 8-bit on iOS. HDR HEVC now asks for the Main 10 profile and SDR HEVC for Main, so the bit depth no longer depends on the platform's encoder.

[0.5.0]: https://git.samhuri.net/sjs/SJSAssetExportSession/compare/0.4.1...0.5.0

## [0.4.1] - 2026-10-07

### Fixed
- Fixed audio tracks going silent partway through long exports that mix tracks with different sample rates
- Fixed exports failing with -12780 on iOS when the source has more audio channels than the output asks for (e.g. a 5.1 QuickTime screen recording exported as stereo AAC). The reader now downmixes to the output channel count instead of leaving it to the writer, which only works on macOS.

[0.4.1]: https://git.samhuri.net/sjs/SJSAssetExportSession/compare/0.4.0...0.4.1

## [0.4.0] - 2025-09-10

### Fixed
- Fixed building with Xcode 26 RC

[0.4.0]: https://git.samhuri.net/sjs/SJSAssetExportSession/compare/0.3.9...0.4.0

## [0.3.9] - 2025-05-25

### Fixed
- Fixed crash on iOS 17 by using a new task instead of assumeIsolated

[0.3.9]: https://git.samhuri.net/sjs/SJSAssetExportSession/compare/0.3.8...0.3.9

## [0.3.8] - 2025-04-04

### Fixed
- Fixed crash when cancelled while writing samples
- Fixed tests with Swift 6.1 on macOS
- Fixed tests in Xcode 16.4 on macOS 15.5
- Fixed warnings in tests in Xcode 16.3

### Changed
- Stopped relying on specific delay in cancellation test
- Updated readme for 0.3.8

[0.3.8]: https://git.samhuri.net/sjs/SJSAssetExportSession/compare/0.3.7...0.3.8

## [0.3.7] - 2025-01-19

### Fixed
- Simplified cancellation and fixed memory leak

[0.3.7]: https://git.samhuri.net/sjs/SJSAssetExportSession/compare/0.3.6...0.3.7

## [0.3.6] - 2025-01-19

### Fixed
- Attempted to fix possible retain cycle

[0.3.6]: https://git.samhuri.net/sjs/SJSAssetExportSession/compare/0.3.5...0.3.6

## [0.3.5] - 2025-01-19

### Fixed
- Improved cancellation response (potential memory leak issue)

### Removed
- Deleted dead code

### Changed
- Extracted BaseTests class for better test organization

[0.3.5]: https://git.samhuri.net/sjs/SJSAssetExportSession/compare/0.3.4...0.3.5

## [0.3.4] - 2024-11-08

### Fixed
- [#3](https://github.com/samsonjs/SJSAssetExportSession/pull/3): Fixed encoding stalling by interleaving audio and video samples - [@samsonjs](https://github.com/samsonjs).

### Changed
- Updated readme with additional documentation

[0.3.4]: https://git.samhuri.net/sjs/SJSAssetExportSession/compare/0.3.3...0.3.4

## [0.3.3] - 2024-10-19

### Changed
- Made AudioOutputSettings and VideoOutputSettings properties public

### Fixed
- Made tests work on iOS 18.0 and iOS 18.1
- Fixed progress test

### Removed
- Removed SampleWriter.duration property

[0.3.3]: https://git.samhuri.net/sjs/SJSAssetExportSession/compare/0.3.2...0.3.3

## [0.3.2] - 2024-10-19

### Fixed
- Fixed release builds by using makeStream for SampleWriter's progress

### Changed
- Updated example in readme to version 0.3.2

[0.3.2]: https://git.samhuri.net/sjs/SJSAssetExportSession/compare/0.3.1...0.3.2

## [0.3.1] - 2024-10-19

### Fixed
- Removed unnecessary Task.yield() to fix intermittent hang

### Changed
- Improved code style and debuggability
- Updated version in readme to 0.3.1

[0.3.1]: https://git.samhuri.net/sjs/SJSAssetExportSession/compare/0.3...0.3.1

## [0.3] - 2024-10-18

### Added
- Made audio/video settings Hashable, Sendable, and Codable

### Changed
- Updated readme for version 0.3
- Fixed SwiftPM instructions in readme

[0.3]: https://git.samhuri.net/sjs/SJSAssetExportSession/compare/0.2...0.3

## [0.2] - 2024-10-04

### Fixed
- [#2](https://github.com/samsonjs/SJSAssetExportSession/pull/2): Fixed spatial audio handling by dropping spatial audio tracks to fix encoding iPhone 16 videos - [@samsonjs](https://github.com/samsonjs).

### Changed
- Code style improvements
- Updated version in readme's SPM example

[0.2]: https://git.samhuri.net/sjs/SJSAssetExportSession/compare/0.1...0.2

## [0.1] - 2024-09-18

### Added
- Initial release as Swift Package
- Alternative to AVAssetExportSession with custom audio/video settings
- Builder pattern API for AudioOutputSettings and VideoOutputSettings
- Flexible raw dictionary API for maximum control
- Progress reporting via AsyncStream
- Support for iOS 17.0+, macOS 14.0+, and visionOS 1.3+
- Swift 6 strict concurrency support
- Comprehensive test suite with multiple video formats

### Changed
- Converted from Xcode project to Swift package
- Made yielding last progress value more reliable
- Set deployment targets to iOS 17, macOS 14, and visionOS 1.3

### Added
- Support for writing metadata on assets
- Documentation for most public API
- README and license files

[0.1]: https://git.samhuri.net/sjs/SJSAssetExportSession/releases/tag/0.1
