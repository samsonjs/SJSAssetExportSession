// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "SJSAssetExportSession",
    platforms: [
        .macOS(.v14),
        .iOS(.v17),
    ],
    products: [
        .library(
            name: "SJSAssetExportSession",
            targets: ["SJSAssetExportSession"]),
    ],
    targets: [
        .target(
            name: "SJSAssetExportSession",
            exclude: ["SJSAssetExportSession.docc"]
        ),
        .testTarget(
            name: "SJSAssetExportSessionTests",
            dependencies: ["SJSAssetExportSession"],
            resources: [
                .process("Resources/test-4k-hdr-hevc-30fps.mov"),
                .process("Resources/test-5.1-audio.mp4"),
                .process("Resources/test-720p-h264-24fps.mov"),
                .process("Resources/test-720p-hdr-pq-hevc-30fps.mov"),
                .process("Resources/test-720p-hdr-pq-incomplete-hevc-30fps.mov"),
                .process("Resources/test-720p-hdr-pq-no-matrix-hevc-30fps.mov"),
                .process("Resources/test-720p-sdr-p3-h264-30fps.mov"),
                .process("Resources/test-720p-twotrack-sdr-pq.mov"),
                .process("Resources/test-no-audio.mp4"),
                .process("Resources/test-no-video.m4a"),
                .process("Resources/test-spatial-audio.mov"),
                .process("Resources/test-x264-1080p-h264-60fps.mp4"),
            ]
        ),
    ]
)
