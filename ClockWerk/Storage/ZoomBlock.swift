import Foundation
import CoreMedia
import CoreGraphics

struct FocusKeyframe: Codable, Equatable, Sendable {
    var time: CMTime     // absolute time in recording
    var point: CGPoint   // normalized 0..1 in video texture coords

    private enum CodingKeys: String, CodingKey {
        case timeSeconds = "time_seconds"
        case x
        case y
    }

    init(time: CMTime, point: CGPoint) {
        self.time = time
        self.point = CGPoint(
            x: min(max(point.x, 0), 1),
            y: min(max(point.y, 0), 1)
        )
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let t = try c.decode(Double.self, forKey: .timeSeconds)
        let x = try c.decode(Double.self, forKey: .x)
        let y = try c.decode(Double.self, forKey: .y)
        self.time = CMTime(seconds: t, preferredTimescale: 600)
        self.point = CGPoint(
            x: min(max(x, 0), 1),
            y: min(max(y, 0), 1)
        )
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(CMTimeGetSeconds(time), forKey: .timeSeconds)
        try c.encode(point.x, forKey: .x)
        try c.encode(point.y, forKey: .y)
    }
}

struct ZoomBlock: Codable, Equatable, Sendable, Identifiable {
    let id: UUID
    var startTime: CMTime
    var endTime: CMTime
    var easeInDuration: CMTime
    var easeOutDuration: CMTime
    var zoomLevel: Double
    var focusKeyframes: [FocusKeyframe]
    var source: Source

    enum Source: String, Codable, Sendable {
        case auto
        case manual
    }

    init(
        id: UUID,
        startTime: CMTime,
        endTime: CMTime,
        easeInDuration: CMTime,
        easeOutDuration: CMTime,
        zoomLevel: Double,
        focusKeyframes: [FocusKeyframe],
        source: Source
    ) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.easeInDuration = CMTimeMaximum(easeInDuration, .zero)
        self.easeOutDuration = CMTimeMaximum(easeOutDuration, .zero)
        self.zoomLevel = min(max(zoomLevel, 1.0), 8.0)
        // Clamping is applied in FocusKeyframe.init, but re-clamp here for safety
        self.focusKeyframes = focusKeyframes.map { kf in
            FocusKeyframe(time: kf.time, point: kf.point)
        }
        self.source = source
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case startSeconds = "start_seconds"
        case endSeconds = "end_seconds"
        case easeInSeconds = "ease_in_seconds"
        case easeOutSeconds = "ease_out_seconds"
        case zoomLevel = "zoom_level"
        case focusKeyframes = "focus_keyframes"
        // Legacy keys for backward compat
        case focusX = "focus_x"
        case focusY = "focus_y"
        case source
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = try c.decode(UUID.self, forKey: .id)
        let start = CMTime(seconds: try c.decode(Double.self, forKey: .startSeconds), preferredTimescale: 600)
        let end = CMTime(seconds: try c.decode(Double.self, forKey: .endSeconds), preferredTimescale: 600)
        let easeIn = CMTime(seconds: try c.decode(Double.self, forKey: .easeInSeconds), preferredTimescale: 600)
        let easeOut = CMTime(seconds: try c.decode(Double.self, forKey: .easeOutSeconds), preferredTimescale: 600)
        let zoomLevel = try c.decode(Double.self, forKey: .zoomLevel)
        let source = try c.decodeIfPresent(Source.self, forKey: .source) ?? .auto

        // Prefer new focus_keyframes; fall back to legacy focus_x / focus_y
        let keyframes: [FocusKeyframe]
        if let decoded = try c.decodeIfPresent([FocusKeyframe].self, forKey: .focusKeyframes), !decoded.isEmpty {
            keyframes = decoded
        } else if let focusX = try c.decodeIfPresent(Double.self, forKey: .focusX),
                  let focusY = try c.decodeIfPresent(Double.self, forKey: .focusY) {
            // Synthesize a single keyframe at startTime from legacy fields
            keyframes = [FocusKeyframe(time: start, point: CGPoint(x: focusX, y: focusY))]
        } else {
            keyframes = []
        }

        self.init(
            id: id,
            startTime: start,
            endTime: end,
            easeInDuration: easeIn,
            easeOutDuration: easeOut,
            zoomLevel: zoomLevel,
            focusKeyframes: keyframes,
            source: source
        )
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(CMTimeGetSeconds(startTime), forKey: .startSeconds)
        try c.encode(CMTimeGetSeconds(endTime), forKey: .endSeconds)
        try c.encode(CMTimeGetSeconds(easeInDuration), forKey: .easeInSeconds)
        try c.encode(CMTimeGetSeconds(easeOutDuration), forKey: .easeOutSeconds)
        try c.encode(zoomLevel, forKey: .zoomLevel)
        try c.encode(focusKeyframes, forKey: .focusKeyframes)
        try c.encode(source, forKey: .source)
    }
}
