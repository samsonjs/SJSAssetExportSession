//
//  VideoOutputSettings.swift
//  SJSAssetExportSession
//
//  Created by Sami Samhuri on 2024-07-07.
//

import AVFoundation
import VideoToolbox

/// A convenient API for constructing video settings dictionaries.
///
/// Construct this by starting with ``VideoOutputSettings/codec(_:size:)`` or ``VideoOutputSettings/codec(_:width:height:)`` and then chaining calls to further customize it, if desired, using ``scaleMode(_:)``, ``fps(_:)``, ``bitrate(_:)``, and ``color(_:)``.
///
/// Setting the fps and colour also needs support from the `AVVideoComposition` and these settings can be applied to them with ``VideoOutputSettings/apply(to:)``.
public struct VideoOutputSettings: Hashable, Sendable, Codable {
    /// Describes an H.264 encoding profile.
    public enum H264Profile: Hashable, Sendable, Codable {
        case baselineAuto, baseline30, baseline31, baseline41
        case mainAuto, main31, main32, main41
        case highAuto, high40, high41

        var level: String {
            switch self {
            case .baselineAuto: AVVideoProfileLevelH264BaselineAutoLevel
            case .baseline30: AVVideoProfileLevelH264Baseline30
            case .baseline31: AVVideoProfileLevelH264Baseline31
            case .baseline41: AVVideoProfileLevelH264Baseline41
            case .mainAuto: AVVideoProfileLevelH264MainAutoLevel
            case .main31: AVVideoProfileLevelH264Main31
            case .main32: AVVideoProfileLevelH264Main32
            case .main41: AVVideoProfileLevelH264Main41
            case .highAuto: AVVideoProfileLevelH264HighAutoLevel
            case .high40: AVVideoProfileLevelH264High40
            case .high41: AVVideoProfileLevelH264High41
            }
        }
    }

    /// Specifies the output codec.
    public enum Codec: Hashable, Sendable, Codable {
        /// H.264 using the associated encoding profile.
        case h264(H264Profile)
        /// HEVC / H.265
        case hevc

        /// Construct Codec.h264 using the default profile `H264Profile.highAuto`.
        public static var h264: Codec {
            .h264(.highAuto)
        }

        var stringValue: String {
            switch self {
            case .h264: AVVideoCodecType.h264.rawValue
            case .hevc: AVVideoCodecType.hevc.rawValue
            }
        }

        /// Without a profile, HEVC's bit depth depends on the platform: the iOS encoder writes
        /// 8 bits even from 10-bit frames with HDR colour properties, and the macOS encoder
        /// writes 10 bits from 10-bit frames even with SDR ones.
        func profileLevel(color: Color?) -> String? {
            switch (self, color) {
            case let (.h264(profile), _): profile.level
            case (.hevc, .hdr): kVTProfileLevel_HEVC_Main10_AutoLevel as String
            case (.hevc, .sdr): kVTProfileLevel_HEVC_Main_AutoLevel as String
            case (.hevc, nil): nil
            }
        }
    }

    /// Specifies whether to use Standard Dynamic Range or High Dynamic Range colours.
    public enum Color: Hashable, Sendable, Codable {
        /// Standard dynamic range colours (BT.709 which roughly corresponds to SRGB)
        case sdr
        /// High dynamic range colours (BT.2020). A source that declares HDR keeps its own
        /// transfer function, so a PQ source exports as PQ; other sources get HLG. H.264
        /// can't carry HDR: asking for it with an H.264 codec throws
        /// ``ExportSession/Error/setupFailure(_:)`` with
        /// ``ExportSession/SetupFailureReason/h264HdrIncompatible``. Use an HEVC codec, or
        /// the settings-dictionary overload, for H.264 HDR.
        case hdr

        var properties: [String: any Sendable] {
            switch self {
            case .sdr:
                [
                    AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                    AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
                ]
            case .hdr:
                [
                    AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
                    AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_2100_HLG,
                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020,
                ]
            }
        }
    }

    /// How the source is scaled to the output size when the two differ.
    public enum ScaleMode: Hashable, Sendable, Codable {
        /// Scale to fit inside the size, keeping the aspect ratio. Video will be pillarboxed or letterboxed.
        case fit
        /// Scale to cover the size, keeping the aspect ratio, and crop what overflows.
        case fill
        /// Scale each axis independently to the size, distorting the picture when the aspect ratio differs.
        case stretch
    }

    public let codec: Codec
    public let size: CGSize
    public let scaleMode: ScaleMode
    public let fps: Int?
    public let bitrate: Int?
    /// The output's colour. Nil lets the codec decide: HEVC keeps the source's colour, with
    /// 10-bit frames for an HDR source as HEVC Main 10 allows; H.264 writes SDR, tone-mapping
    /// HDR sources and keeping the declared colour of SDR ones. Asking for ``Color/hdr`` with
    /// an H.264 codec throws ``ExportSession/Error/setupFailure(_:)``.
    public let color: Color?

    /// Starts with the given codec and size, scaling to fit by default.
    public static func codec(_ codec: Codec, size: CGSize) -> VideoOutputSettings {
        .init(codec: codec, size: size, scaleMode: .fit, fps: nil, bitrate: nil, color: nil)
    }

    public static func codec(_ codec: Codec, width: Int, height: Int) -> VideoOutputSettings {
        .codec(codec, size: CGSize(width: width, height: height))
    }

    public func scaleMode(_ scaleMode: ScaleMode) -> VideoOutputSettings {
        .init(codec: codec, size: size, scaleMode: scaleMode, fps: fps, bitrate: bitrate, color: color)
    }

    public func fps(_ fps: Int?) -> VideoOutputSettings {
        .init(codec: codec, size: size, scaleMode: scaleMode, fps: fps, bitrate: bitrate, color: color)
    }

    public func bitrate(_ bitrate: Int?) -> VideoOutputSettings {
        .init(codec: codec, size: size, scaleMode: scaleMode, fps: fps, bitrate: bitrate, color: color)
    }

    public func color(_ color: Color?) -> VideoOutputSettings {
        .init(codec: codec, size: size, scaleMode: scaleMode, fps: fps, bitrate: bitrate, color: color)
    }

    public var settingsDictionary: [String: any Sendable] {
        var result: [String: any Sendable] = [
            AVVideoCodecKey: codec.stringValue,
            AVVideoWidthKey: NSNumber(value: Int(size.width)),
            AVVideoHeightKey: NSNumber(value: Int(size.height)),
        ]
        var compressionDict: [String: any Sendable] = [:]
        if let profileLevel = codec.profileLevel(color: color) {
            compressionDict[AVVideoProfileLevelKey] = profileLevel
        }
        if let bitrate {
            compressionDict[AVVideoAverageBitRateKey] = NSNumber(value: bitrate)
        }
        if !compressionDict.isEmpty {
            result[AVVideoCompressionPropertiesKey] = compressionDict
        }
        if let color {
            result[AVVideoColorPropertiesKey] = color.properties
        }
        return result
    }

    /// Applies the subset of relevant settings to the given video composition, namely render size, fps and colour.
    ///
    /// Setting the render size doesn't scale the video, so a smaller size crops the frame unless the composition's layer instructions scale it.
    public func apply(to videoComposition: AVMutableVideoComposition) {
        videoComposition.renderSize = size
        _ = videoComposition.applyingFrameRateAndColour(self)
    }
}

extension VideoOutputSettings {
    // Settings encoded before there was a scale mode have no value for it.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            codec: container.decode(Codec.self, forKey: .codec),
            size: container.decode(CGSize.self, forKey: .size),
            scaleMode: container.decodeIfPresent(ScaleMode.self, forKey: .scaleMode) ?? .fit,
            fps: container.decodeIfPresent(Int.self, forKey: .fps),
            bitrate: container.decodeIfPresent(Int.self, forKey: .bitrate),
            color: container.decodeIfPresent(Color.self, forKey: .color)
        )
    }
}

extension AVMutableVideoComposition {
    /// Stamps the source's declared colour onto the composition. ``applyingFrameRateAndColour(_:)``
    /// runs after it, so an explicit colour in the settings overrides the stamp.
    func applyingSourceColour(_ colour: SourceColour) -> AVMutableVideoComposition {
        colorPrimaries = colour.colorPrimaries
        colorTransferFunction = colour.transferFunction
        colorYCbCrMatrix = colour.yCbCrMatrix
        return self
    }

    func applyingFrameRateAndColour(_ settings: VideoOutputSettings) -> AVMutableVideoComposition {
        if let fps = settings.fps {
            sourceTrackIDForFrameTiming = kCMPersistentTrackID_Invalid
            frameDuration = CMTime(seconds: 1.0 / Double(fps), preferredTimescale: 600)
        }
        switch settings.color {
        case nil:
            // Keep the colour the composition carries — the source's, stamped by
            // applyingSourceColour(_:).
            break
        case .sdr:
            colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
            colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
            colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        case .hdr:
            // Keep the composition's HDR colour — a PQ source stays PQ — and write the HLG
            // triple only when the source declares no HDR.
            if !isHDR {
                colorPrimaries = AVVideoColorPrimaries_ITU_R_2020
                colorTransferFunction = AVVideoTransferFunction_ITU_R_2100_HLG
                colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_2020
            }
        }
        return self
    }
}
