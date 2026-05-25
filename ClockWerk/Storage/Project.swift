import Foundation
import CoreMedia

// MARK: - Project

struct Project: Equatable, Codable, Sendable {
    var trim: TrimRange
    var canvasAspect: CanvasAspect
    var background: BackgroundStyle
    var backgroundBlur: Double
    var padding: Double
    var cornerRadius: Double
    var shadow: ShadowStyle
    var audio: AudioMix
    var zoomBlocks: [ZoomBlock] = []
    var zoomAutoDetectionRun: Bool = false

    init(
        trim: TrimRange,
        canvasAspect: CanvasAspect = .ratio16_9,
        background: BackgroundStyle = .gradient(id: "gradient.default"),
        backgroundBlur: Double = 0,
        padding: Double = 0.08,
        cornerRadius: Double = 12,
        shadow: ShadowStyle = ShadowStyle(),
        audio: AudioMix = AudioMix(),
        zoomBlocks: [ZoomBlock] = [],
        zoomAutoDetectionRun: Bool = false
    ) {
        self.trim = trim
        self.canvasAspect = canvasAspect
        self.background = background
        self.backgroundBlur = backgroundBlur.clamped(to: 0...1)
        self.padding = padding.clamped(to: 0...0.2)
        self.cornerRadius = cornerRadius.clamped(to: 0...40)
        self.shadow = shadow
        self.audio = audio
        self.zoomBlocks = zoomBlocks
        self.zoomAutoDetectionRun = zoomAutoDetectionRun
    }

    private enum CodingKeys: String, CodingKey {
        case trim
        case canvasAspect = "canvas_aspect"
        case background
        case backgroundBlur = "background_blur"
        case padding
        case cornerRadius = "corner_radius"
        case shadow
        case audio
        case zoomBlocks = "zoom_blocks"
        case zoomAutoDetectionRun = "zoom_auto_detection_run"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.trim = try c.decode(TrimRange.self, forKey: .trim)
        self.canvasAspect = try c.decodeIfPresent(CanvasAspect.self, forKey: .canvasAspect) ?? .ratio16_9
        self.background = try c.decodeIfPresent(BackgroundStyle.self, forKey: .background) ?? .gradient(id: "gradient.default")
        self.backgroundBlur = (try c.decodeIfPresent(Double.self, forKey: .backgroundBlur) ?? 0).clamped(to: 0...1)
        self.padding = (try c.decodeIfPresent(Double.self, forKey: .padding) ?? 0.08).clamped(to: 0...0.2)
        self.cornerRadius = (try c.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? 12).clamped(to: 0...40)
        self.shadow = try c.decodeIfPresent(ShadowStyle.self, forKey: .shadow) ?? ShadowStyle()
        self.audio = try c.decodeIfPresent(AudioMix.self, forKey: .audio) ?? AudioMix()
        self.zoomBlocks = try c.decodeIfPresent([ZoomBlock].self, forKey: .zoomBlocks) ?? []
        self.zoomAutoDetectionRun = try c.decodeIfPresent(Bool.self, forKey: .zoomAutoDetectionRun) ?? false
    }
}

// MARK: - JSON helpers

extension Project {
    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        return e
    }()
    static let decoder = JSONDecoder()
}

// MARK: - CanvasAspect

enum CanvasAspect: String, Codable, Sendable, CaseIterable {
    case ratio16_9 = "ratio_16_9"
}

// MARK: - BackgroundStyle

enum BackgroundStyle: Equatable, Codable, Sendable {
    case wallpaper(id: String)
    case gradient(id: String)
    case color(r: Double, g: Double, b: Double, a: Double)
    case image(bookmarkData: Data)
    case none

    private enum CodingKeys: String, CodingKey { case kind, id, r, g, b, a, bookmark_data }
    private enum Kind: String, Codable { case wallpaper, gradient, color, image, none }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .wallpaper(let id):
            try c.encode(Kind.wallpaper, forKey: .kind)
            try c.encode(id, forKey: .id)
        case .gradient(let id):
            try c.encode(Kind.gradient, forKey: .kind)
            try c.encode(id, forKey: .id)
        case .color(let r, let g, let b, let a):
            try c.encode(Kind.color, forKey: .kind)
            try c.encode(r, forKey: .r)
            try c.encode(g, forKey: .g)
            try c.encode(b, forKey: .b)
            try c.encode(a, forKey: .a)
        case .image(let bookmarkData):
            try c.encode(Kind.image, forKey: .kind)
            try c.encode(bookmarkData, forKey: .bookmark_data)
        case .none:
            try c.encode(Kind.none, forKey: .kind)
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try c.decode(Kind.self, forKey: .kind)
        switch kind {
        case .wallpaper: self = .wallpaper(id: try c.decode(String.self, forKey: .id))
        case .gradient:  self = .gradient(id: try c.decode(String.self, forKey: .id))
        case .color:
            self = .color(
                r: try c.decode(Double.self, forKey: .r),
                g: try c.decode(Double.self, forKey: .g),
                b: try c.decode(Double.self, forKey: .b),
                a: try c.decode(Double.self, forKey: .a)
            )
        case .image:     self = .image(bookmarkData: try c.decode(Data.self, forKey: .bookmark_data))
        case .none:      self = .none
        }
    }
}

// MARK: - ShadowStyle

struct ShadowStyle: Equatable, Codable, Sendable {
    var enabled: Bool
    var radius: Double      // points
    var opacity: Double     // 0...1

    init(enabled: Bool = true, radius: Double = 24, opacity: Double = 0.35) {
        self.enabled = enabled
        self.radius = max(0, radius)
        self.opacity = opacity.clamped(to: 0...1)
    }
}

// MARK: - AudioMix

struct AudioMix: Equatable, Codable, Sendable {
    var micVolume: Double    // 0...1.5
    var micMuted: Bool
    var systemVolume: Double
    var systemMuted: Bool

    init(
        micVolume: Double = 1.0,
        micMuted: Bool = false,
        systemVolume: Double = 1.0,
        systemMuted: Bool = false
    ) {
        self.micVolume = micVolume.clamped(to: 0...1.5)
        self.micMuted = micMuted
        self.systemVolume = systemVolume.clamped(to: 0...1.5)
        self.systemMuted = systemMuted
    }

    var effectiveMicVolume: Double { micMuted ? 0 : micVolume }
    var effectiveSystemVolume: Double { systemMuted ? 0 : systemVolume }

    private enum CodingKeys: String, CodingKey {
        case micVolume = "mic_volume"
        case micMuted = "mic_muted"
        case systemVolume = "system_volume"
        case systemMuted = "system_muted"
    }
}

// MARK: - TrimRange

struct TrimRange: Equatable, Codable, Sendable {
    var inTime: CMTime
    var outTime: CMTime

    var duration: CMTime { CMTimeSubtract(outTime, inTime) }
    var isValid: Bool { inTime < outTime }

    static var zeroToOneSecond: TrimRange {
        TrimRange(
            inTime: CMTime(seconds: 0, preferredTimescale: 600),
            outTime: CMTime(seconds: 1, preferredTimescale: 600)
        )
    }

    /// Clamps an arbitrary (in, out) to [0, duration], enforcing a 1-second minimum
    /// clip length when feasible.
    static func clamped(inTime: CMTime, outTime: CMTime, duration: CMTime) -> TrimRange {
        let zero = CMTime.zero
        var cIn = max(inTime, zero)
        var cOut = min(outTime, duration)
        if cOut <= cIn {
            cOut = cIn
        }
        let one = CMTime(seconds: 1, preferredTimescale: 600)
        if CMTimeSubtract(cOut, cIn) < one {
            let availableAfter = CMTimeSubtract(duration, cIn)
            if availableAfter >= one {
                cOut = CMTimeAdd(cIn, one)
            } else {
                let candidate = CMTimeSubtract(duration, one)
                if candidate >= zero {
                    cIn = candidate
                    cOut = duration
                } else {
                    cIn = zero
                    cOut = duration
                }
            }
        }
        return TrimRange(inTime: cIn, outTime: cOut)
    }

    private enum CodingKeys: String, CodingKey {
        case inSeconds = "in_seconds"
        case outSeconds = "out_seconds"
        case timescale
    }

    init(inTime: CMTime, outTime: CMTime) {
        self.inTime = inTime
        self.outTime = outTime
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let inSeconds = try c.decode(Double.self, forKey: .inSeconds)
        let outSeconds = try c.decode(Double.self, forKey: .outSeconds)
        let timescale = try c.decodeIfPresent(CMTimeScale.self, forKey: .timescale) ?? 600
        self.inTime = CMTime(seconds: inSeconds, preferredTimescale: timescale)
        self.outTime = CMTime(seconds: outSeconds, preferredTimescale: timescale)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(CMTimeGetSeconds(inTime), forKey: .inSeconds)
        try c.encode(CMTimeGetSeconds(outTime), forKey: .outSeconds)
        try c.encode(inTime.timescale, forKey: .timescale)
    }
}

// MARK: - Clamping helper

extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
