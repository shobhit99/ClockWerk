import Foundation
import AVFoundation

struct ExportSettings: Equatable, Sendable {
    var outputURL: URL
    var resolution: CGSize = CGSize(width: 1920, height: 1080)
    var bitrate: Int = 10_000_000
    var fps: Int = 60
    var codec: ExportCodec = .h264
    var includeAudio: Bool = true
}

enum ExportCodec: String, CaseIterable, Sendable {
    case h264
    case hevc

    var displayName: String {
        switch self {
        case .h264: return "H.264"
        case .hevc: return "HEVC"
        }
    }

    /// The string-form AVFoundation codec identifier (used for AVVideoCodecKey).
    var avFoundationCodecString: String {
        switch self {
        case .h264: return AVVideoCodecType.h264.rawValue
        case .hevc: return AVVideoCodecType.hevc.rawValue
        }
    }
}

enum ExportResolution: String, CaseIterable, Sendable {
    case hd720
    case hd1080
    case uhd4k

    var displayName: String {
        switch self {
        case .hd720:  return "720p (1280×720)"
        case .hd1080: return "1080p (1920×1080)"
        case .uhd4k:  return "4K (3840×2160)"
        }
    }

    var size: CGSize {
        switch self {
        case .hd720:  return CGSize(width: 1280, height: 720)
        case .hd1080: return CGSize(width: 1920, height: 1080)
        case .uhd4k:  return CGSize(width: 3840, height: 2160)
        }
    }

    static func from(size: CGSize) -> ExportResolution {
        for r in allCases where r.size == size { return r }
        return .hd1080
    }
}
