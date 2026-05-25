import Foundation
import CoreMedia
import CoreGraphics

struct ZoomBlock: Codable, Equatable, Sendable, Identifiable {
    let id: UUID
    var startTime: CMTime
    var endTime: CMTime
    var easeInDuration: CMTime
    var easeOutDuration: CMTime
    var zoomLevel: Double
    var focusPoint: CGPoint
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
        focusPoint: CGPoint,
        source: Source
    ) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.easeInDuration = CMTimeMaximum(easeInDuration, .zero)
        self.easeOutDuration = CMTimeMaximum(easeOutDuration, .zero)
        self.zoomLevel = min(max(zoomLevel, 1.0), 8.0)
        self.focusPoint = CGPoint(
            x: min(max(focusPoint.x, 0), 1),
            y: min(max(focusPoint.y, 0), 1)
        )
        self.source = source
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case startSeconds = "start_seconds"
        case endSeconds = "end_seconds"
        case easeInSeconds = "ease_in_seconds"
        case easeOutSeconds = "ease_out_seconds"
        case zoomLevel = "zoom_level"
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
        let focusX = try c.decode(Double.self, forKey: .focusX)
        let focusY = try c.decode(Double.self, forKey: .focusY)
        let source = try c.decodeIfPresent(Source.self, forKey: .source) ?? .auto

        self.init(
            id: id,
            startTime: start,
            endTime: end,
            easeInDuration: easeIn,
            easeOutDuration: easeOut,
            zoomLevel: zoomLevel,
            focusPoint: CGPoint(x: focusX, y: focusY),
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
        try c.encode(focusPoint.x, forKey: .focusX)
        try c.encode(focusPoint.y, forKey: .focusY)
        try c.encode(source, forKey: .source)
    }
}
