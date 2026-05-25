import Foundation

struct Metadata: Equatable, Codable {
    let schemaVersion: Int
    let appVersion: String
    let createdAt: Date
    let durationMs: Int
    let sourceInfo: SourceInfo
    let video: Video
    let audio: Audio
    let diagnostics: Diagnostics

    enum SourceInfo: Equatable, Codable {
        case display(displayId: UInt32, displayName: String)
        case window(windowId: UInt32, ownerName: String, title: String)

        private enum CodingKeys: String, CodingKey { case kind, displayId = "display_id", displayName = "display_name", windowId = "window_id", ownerName = "owner_name", title }
        private enum Kind: String, Codable { case display, window }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .display(let id, let name):
                try c.encode(Kind.display, forKey: .kind)
                try c.encode(id, forKey: .displayId)
                try c.encode(name, forKey: .displayName)
            case .window(let id, let owner, let title):
                try c.encode(Kind.window, forKey: .kind)
                try c.encode(id, forKey: .windowId)
                try c.encode(owner, forKey: .ownerName)
                try c.encode(title, forKey: .title)
            }
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            switch try c.decode(Kind.self, forKey: .kind) {
            case .display:
                self = .display(
                    displayId: try c.decode(UInt32.self, forKey: .displayId),
                    displayName: try c.decode(String.self, forKey: .displayName)
                )
            case .window:
                self = .window(
                    windowId: try c.decode(UInt32.self, forKey: .windowId),
                    ownerName: try c.decode(String.self, forKey: .ownerName),
                    title: try c.decode(String.self, forKey: .title)
                )
            }
        }
    }

    struct Video: Equatable, Codable {
        let width: Int
        let height: Int
        let fps: Int
        let codec: String
        let colorSpace: String

        private enum CodingKeys: String, CodingKey { case width, height, fps, codec, colorSpace = "color_space" }
    }

    struct Audio: Equatable, Codable {
        let micDeviceUID: String
        let sampleRateHz: Int
        let channelCount: Int
        var micFilePresent: Bool = false
        var systemAudioFilePresent: Bool = false

        private enum CodingKeys: String, CodingKey {
            case micDeviceUID = "mic_device_uid"
            case sampleRateHz = "sample_rate_hz"
            case channelCount = "channel_count"
            case micFilePresent = "mic_file_present"
            case systemAudioFilePresent = "system_audio_file_present"
        }
    }

    struct Diagnostics: Equatable, Codable {
        var droppedVideoFrames: Int
        var droppedMicBuffers: Int
        var droppedSystemAudioBuffers: Int
        var micDisconnectedAtMs: Int?
        var cursorTapDisabledCount: Int

        private enum CodingKeys: String, CodingKey {
            case droppedVideoFrames = "dropped_video_frames"
            case droppedMicBuffers = "dropped_mic_buffers"
            case droppedSystemAudioBuffers = "dropped_system_audio_buffers"
            case micDisconnectedAtMs = "mic_disconnected_at_ms"
            case cursorTapDisabledCount = "cursor_tap_disabled_count"
        }
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case appVersion = "app_version"
        case createdAt = "created_at"
        case durationMs = "duration_ms"
        case sourceInfo = "source_info"
        case video, audio, diagnostics
    }
}

extension Metadata {
    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
