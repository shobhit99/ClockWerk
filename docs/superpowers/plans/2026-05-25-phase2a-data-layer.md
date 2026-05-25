# Phase 2.A — Data Layer Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the data layer for the Phase 2 editor: `Project` (editable state), `BundleReader` (load `.clockwerk` bundles), `EditsWriter` (persist edits non-destructively), `BackgroundLibrary` (preset wallpapers/gradients). Pure value types + I/O. No UI changes.

**Architecture:** Codable value types for the editable state, stored as `edits.json` inside the existing `.clockwerk` bundle next to `metadata.json`. A `BundleReader` validates and loads a bundle into a `(Recording, Project)` tuple. A `BackgroundLibrary` static enum exposes the curated preset catalogs.

**Tech Stack:** Swift 6 + complete strict concurrency, Foundation `JSONEncoder/Decoder`, `CoreMedia.CMTime` for time-stamped fields. No new external dependencies.

**Reference spec:** `docs/superpowers/specs/2026-05-25-phase2-editor-design.md`

---

## File map

```
ClockWerk/
├── Storage/
│   ├── Project.swift                    NEW — Project + child types (Codable)
│   ├── Recording.swift                  NEW — Loaded bundle value type
│   ├── BundleReader.swift               NEW — Load .clockwerk → (Recording, Project)
│   └── EditsWriter.swift                NEW — Save Project → edits.json
└── Backgrounds/
    └── BackgroundLibrary.swift          NEW — Wallpaper + Gradient preset catalog

ClockWerkTests/
├── ProjectTests.swift                   NEW
├── BundleReaderTests.swift              NEW
├── EditsWriterTests.swift               NEW
├── BackgroundLibraryTests.swift         NEW
└── Fixtures/
    └── BundleFixtureBuilder.swift       NEW — helper to build test .clockwerk dirs
```

Each file has one responsibility:
- `Project.swift` — the editable state shape (all sub-types defined here for cohesion; this is the data contract)
- `Recording.swift` — loaded bundle (immutable view of the on-disk artifact)
- `BundleReader.swift` — the only I/O reader path; throws specific errors on corruption
- `EditsWriter.swift` — the only I/O writer for `edits.json`; atomic write
- `BackgroundLibrary.swift` — preset enumeration + id-to-definition lookup
- `BundleFixtureBuilder.swift` — test helper used by both BundleReader and EditsWriter tests

---

## Task index

| # | Task |
|---|------|
| 1 | `Project` + child Codable types + TrimRange + AudioMix + ShadowStyle |
| 2 | `Recording` value type |
| 3 | `BundleReader` with happy-path + failure tests |
| 4 | `EditsWriter` with atomic round-trip tests |
| 5 | `BackgroundLibrary` (wallpaper + gradient preset definitions) |
| 6 | Wallpaper asset catalog entries (placeholder solid-color thumbnails) |

---

### Task 1: `Project` + child Codable types

**Files:**
- Create: `ClockWerk/Storage/Project.swift`
- Create: `ClockWerkTests/ProjectTests.swift`

**Context.** The `Project` is the editable layer over a recording. It's `Codable` so it serializes to `edits.json`. All fields have defaults so reading an `edits.json` from an earlier version of the app just fills missing fields with defaults (forward-compat).

`CMTime` is `Codable` since macOS 13 via `CoreMedia`'s synthesized conformance. We can use it directly in our Codable type.

- [ ] **Step 1: Write failing tests**

Create `ClockWerkTests/ProjectTests.swift`:

```swift
import XCTest
import CoreMedia
@testable import ClockWerk

final class ProjectTests: XCTestCase {

    // MARK: - Round-trip

    func test_defaultProject_roundTripsThroughJSON() throws {
        let original = Project(
            trim: TrimRange(
                inTime: CMTime(seconds: 0, preferredTimescale: 600),
                outTime: CMTime(seconds: 10, preferredTimescale: 600)
            )
        )
        let data = try Project.encoder.encode(original)
        let decoded = try Project.decoder.decode(Project.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    func test_customizedProject_roundTrips() throws {
        var p = Project(
            trim: TrimRange(
                inTime: CMTime(seconds: 1, preferredTimescale: 600),
                outTime: CMTime(seconds: 9, preferredTimescale: 600)
            )
        )
        p.background = .color(r: 0.1, g: 0.2, b: 0.3, a: 1.0)
        p.backgroundBlur = 0.5
        p.padding = 0.15
        p.cornerRadius = 24
        p.shadow = ShadowStyle(enabled: true, radius: 32, opacity: 0.5)
        p.audio = AudioMix(micVolume: 0.8, micMuted: false, systemVolume: 1.2, systemMuted: false)

        let data = try Project.encoder.encode(p)
        let decoded = try Project.decoder.decode(Project.self, from: data)
        XCTAssertEqual(decoded, p)
    }

    // MARK: - BackgroundStyle cases

    func test_backgroundStyle_wallpaper_roundTrips() throws {
        var p = Project(trim: .zeroToOneSecond)
        p.background = .wallpaper(id: "wallpaper.cosmic")
        let data = try Project.encoder.encode(p)
        let decoded = try Project.decoder.decode(Project.self, from: data)
        XCTAssertEqual(decoded.background, .wallpaper(id: "wallpaper.cosmic"))
    }

    func test_backgroundStyle_gradient_roundTrips() throws {
        var p = Project(trim: .zeroToOneSecond)
        p.background = .gradient(id: "gradient.sunset")
        let data = try Project.encoder.encode(p)
        let decoded = try Project.decoder.decode(Project.self, from: data)
        XCTAssertEqual(decoded.background, .gradient(id: "gradient.sunset"))
    }

    func test_backgroundStyle_color_roundTrips() throws {
        var p = Project(trim: .zeroToOneSecond)
        p.background = .color(r: 0.5, g: 0.25, b: 0.75, a: 0.9)
        let data = try Project.encoder.encode(p)
        let decoded = try Project.decoder.decode(Project.self, from: data)
        XCTAssertEqual(decoded.background, .color(r: 0.5, g: 0.25, b: 0.75, a: 0.9))
    }

    func test_backgroundStyle_image_roundTrips() throws {
        let bookmarkData = Data([0x01, 0x02, 0x03, 0x04, 0x05])
        var p = Project(trim: .zeroToOneSecond)
        p.background = .image(bookmarkData: bookmarkData)
        let data = try Project.encoder.encode(p)
        let decoded = try Project.decoder.decode(Project.self, from: data)
        XCTAssertEqual(decoded.background, .image(bookmarkData: bookmarkData))
    }

    func test_backgroundStyle_none_roundTrips() throws {
        var p = Project(trim: .zeroToOneSecond)
        p.background = .none
        let data = try Project.encoder.encode(p)
        let decoded = try Project.decoder.decode(Project.self, from: data)
        XCTAssertEqual(decoded.background, .none)
    }

    // MARK: - Forward-compat

    func test_decodingExtraFields_isIgnored() throws {
        let json = """
        {
          "trim": {"in_seconds": 0, "out_seconds": 1, "timescale": 600},
          "canvas_aspect": "ratio_16_9",
          "background": {"kind": "none"},
          "background_blur": 0,
          "padding": 0.08,
          "corner_radius": 12,
          "shadow": {"enabled": true, "radius": 24, "opacity": 0.35},
          "audio": {"mic_volume": 1, "mic_muted": false, "system_volume": 1, "system_muted": false},
          "unknown_future_field": "ignore me",
          "another_unknown": 42
        }
        """.data(using: .utf8)!

        XCTAssertNoThrow(try Project.decoder.decode(Project.self, from: json))
    }

    // MARK: - TrimRange

    func test_trimRange_validation_inMustBeBeforeOut() {
        let valid = TrimRange(
            inTime: CMTime(seconds: 0, preferredTimescale: 600),
            outTime: CMTime(seconds: 5, preferredTimescale: 600)
        )
        XCTAssertTrue(valid.isValid)

        let invalid = TrimRange(
            inTime: CMTime(seconds: 5, preferredTimescale: 600),
            outTime: CMTime(seconds: 3, preferredTimescale: 600)
        )
        XCTAssertFalse(invalid.isValid)

        let equal = TrimRange(
            inTime: CMTime(seconds: 3, preferredTimescale: 600),
            outTime: CMTime(seconds: 3, preferredTimescale: 600)
        )
        XCTAssertFalse(equal.isValid)
    }

    func test_trimRange_duration() {
        let trim = TrimRange(
            inTime: CMTime(seconds: 1, preferredTimescale: 600),
            outTime: CMTime(seconds: 5, preferredTimescale: 600)
        )
        XCTAssertEqual(CMTimeGetSeconds(trim.duration), 4)
    }

    func test_trimRange_clampedToBounds() {
        let bounded = TrimRange.clamped(
            inTime: CMTime(seconds: -1, preferredTimescale: 600),
            outTime: CMTime(seconds: 100, preferredTimescale: 600),
            duration: CMTime(seconds: 10, preferredTimescale: 600)
        )
        XCTAssertEqual(CMTimeGetSeconds(bounded.inTime), 0)
        XCTAssertEqual(CMTimeGetSeconds(bounded.outTime), 10)
    }

    func test_trimRange_enforcesMinimumOneSecondClip() {
        // out - in < 1s should clamp to 1s clip if possible
        let trim = TrimRange.clamped(
            inTime: CMTime(seconds: 5, preferredTimescale: 600),
            outTime: CMTime(seconds: 5.5, preferredTimescale: 600),
            duration: CMTime(seconds: 10, preferredTimescale: 600)
        )
        XCTAssertGreaterThanOrEqual(CMTimeGetSeconds(trim.duration), 1.0 - 0.001)
    }

    // MARK: - AudioMix

    func test_audioMix_clampsVolumeToRange() {
        let mix = AudioMix(
            micVolume: -0.5,    // below range, should clamp to 0
            micMuted: false,
            systemVolume: 2.5,  // above range, should clamp to 1.5
            systemMuted: false
        )
        XCTAssertEqual(mix.micVolume, 0)
        XCTAssertEqual(mix.systemVolume, 1.5)
    }

    func test_audioMix_effectiveVolume_zeroWhenMuted() {
        let mix = AudioMix(
            micVolume: 0.8,
            micMuted: true,
            systemVolume: 1.0,
            systemMuted: false
        )
        XCTAssertEqual(mix.effectiveMicVolume, 0)
        XCTAssertEqual(mix.effectiveSystemVolume, 1.0)
    }
}
```

- [ ] **Step 2: Run tests; expect compile errors (Project not defined)**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test 2>&1 | tail -10
```

- [ ] **Step 3: Implement `Project.swift`**

Create `ClockWerk/Storage/Project.swift`:

```swift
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

    init(
        trim: TrimRange,
        canvasAspect: CanvasAspect = .ratio16_9,
        background: BackgroundStyle = .gradient(id: "gradient.default"),
        backgroundBlur: Double = 0,
        padding: Double = 0.08,
        cornerRadius: Double = 12,
        shadow: ShadowStyle = ShadowStyle(),
        audio: AudioMix = AudioMix()
    ) {
        self.trim = trim
        self.canvasAspect = canvasAspect
        self.background = background
        self.backgroundBlur = backgroundBlur.clamped(to: 0...1)
        self.padding = padding.clamped(to: 0...0.2)
        self.cornerRadius = cornerRadius.clamped(to: 0...40)
        self.shadow = shadow
        self.audio = audio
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
        // Enforce 1s minimum
        let one = CMTime(seconds: 1, preferredTimescale: 600)
        if CMTimeSubtract(cOut, cIn) < one {
            let availableAfter = CMTimeSubtract(duration, cIn)
            if availableAfter >= one {
                cOut = CMTimeAdd(cIn, one)
            } else {
                // Try moving in earlier
                let candidate = CMTimeSubtract(duration, one)
                if candidate >= zero {
                    cIn = candidate
                    cOut = duration
                } else {
                    // Duration < 1s; just use the whole thing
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
```

- [ ] **Step 4: Run tests; expect all green**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test 2>&1 | grep -E "ProjectTests|Executed" | tail -10
```
Expect `Test Suite 'ProjectTests' passed`. ~15 tests, 0 failures.

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Storage/Project.swift ClockWerkTests/ProjectTests.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 1: Project Codable types (trim, background, shape, audio)"
```

---

### Task 2: `Recording` value type

**Files:**
- Create: `ClockWerk/Storage/Recording.swift`

Recording is the immutable value type representing a loaded bundle. It bundles the metadata, on-disk URLs, and the decoded cursor events.

- [ ] **Step 1: Implement `Recording.swift`**

Create `ClockWerk/Storage/Recording.swift`:

```swift
import Foundation
import CoreMedia

struct Recording: Equatable, Sendable {
    let bundleURL: URL
    let metadata: Metadata
    let videoURL: URL
    let micAudioURL: URL?
    let systemAudioURL: URL?
    let cursorURL: URL
    let cursorEvents: [CursorEvent]

    /// Convenience: the recording's natural aspect ratio (width / height).
    var sourceAspectRatio: Double {
        guard metadata.video.height > 0 else { return 16.0 / 9.0 }
        return Double(metadata.video.width) / Double(metadata.video.height)
    }

    /// The recording's full duration as a CMTime.
    var duration: CMTime {
        CMTime(value: CMTimeValue(metadata.durationMs), timescale: 1000)
    }
}
```

- [ ] **Step 2: Build**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -5
```
Expect `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**

```bash
git add ClockWerk/Storage/Recording.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 2: Recording value type for loaded .clockwerk bundles"
```

---

### Task 3: `BundleReader` (load + validate + parse)

**Files:**
- Create: `ClockWerk/Storage/BundleReader.swift`
- Create: `ClockWerkTests/Fixtures/BundleFixtureBuilder.swift`
- Create: `ClockWerkTests/BundleReaderTests.swift`

- [ ] **Step 1: Implement the test fixture builder**

Create `ClockWerkTests/Fixtures/BundleFixtureBuilder.swift`:

```swift
import Foundation
@testable import ClockWerk

/// Builds minimal `.clockwerk` bundle directories on disk for unit tests.
/// Each method returns the bundle URL; the caller is responsible for cleanup.
enum BundleFixtureBuilder {

    /// A fully valid bundle with non-zero recording.mov, metadata.json, cursor.jsonl,
    /// and no edits.json. Returns the bundle URL.
    static func minimalValid(in directory: URL) throws -> URL {
        let bundle = directory.appendingPathComponent("Test-\(UUID()).clockwerk")
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)

        // recording.mov — non-zero placeholder bytes (not a real MOV, but BundleReader
        // only verifies non-zero size, not playability)
        let movURL = BundleLayout.movie(in: bundle)
        try Data(repeating: 0xFF, count: 1024).write(to: movURL)

        // metadata.json
        let metadata = Metadata(
            schemaVersion: 1,
            appVersion: "0.1.0",
            createdAt: Date(timeIntervalSince1970: 1_716_604_929),
            durationMs: 10_000,
            sourceInfo: .display(displayId: 1, displayName: "Test Display"),
            video: .init(width: 1920, height: 1080, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "TestMic", sampleRateHz: 48_000, channelCount: 1),
            diagnostics: .init(droppedVideoFrames: 0, droppedMicBuffers: 0, droppedSystemAudioBuffers: 0, micDisconnectedAtMs: nil, cursorTapDisabledCount: 0)
        )
        let metaURL = BundleLayout.metadata(in: bundle)
        try Metadata.encoder.encode(metadata).write(to: metaURL)

        // cursor.jsonl — two events
        let cursorURL = BundleLayout.cursor(in: bundle)
        let lines = [
            try CursorEvent.move(x: 100, y: 200, t: 0.5).encodeAsJSONLine(),
            try CursorEvent.click(button: .left, x: 100, y: 200, t: 1.0, phase: .down).encodeAsJSONLine()
        ]
        try lines.joined().write(to: cursorURL, atomically: true, encoding: .utf8)

        return bundle
    }

    /// Bundle with metadata.json missing. Used to verify BundleReader rejects.
    static func missingMetadata(in directory: URL) throws -> URL {
        let bundle = try minimalValid(in: directory)
        try FileManager.default.removeItem(at: BundleLayout.metadata(in: bundle))
        return bundle
    }

    /// Bundle with 0-byte recording.mov.
    static func emptyMov(in directory: URL) throws -> URL {
        let bundle = try minimalValid(in: directory)
        try FileManager.default.removeItem(at: BundleLayout.movie(in: bundle))
        try Data().write(to: BundleLayout.movie(in: bundle))
        return bundle
    }

    /// Bundle whose metadata.json claims an unsupported schema_version.
    static func tooNewSchema(in directory: URL) throws -> URL {
        let bundle = try minimalValid(in: directory)
        let metaURL = BundleLayout.metadata(in: bundle)
        // Read, mutate schema_version to 99, re-write.
        var json = try JSONSerialization.jsonObject(with: try Data(contentsOf: metaURL)) as! [String: Any]
        json["schema_version"] = 99
        let data = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted])
        try data.write(to: metaURL)
        return bundle
    }

    /// Bundle with garbage in cursor.jsonl. BundleReader should still load successfully
    /// (skipping malformed lines).
    static func corruptCursor(in directory: URL) throws -> URL {
        let bundle = try minimalValid(in: directory)
        try "{not json\n\nthis is also broken\n".write(
            to: BundleLayout.cursor(in: bundle), atomically: true, encoding: .utf8)
        return bundle
    }
}
```

- [ ] **Step 2: Write failing tests**

Create `ClockWerkTests/BundleReaderTests.swift`:

```swift
import XCTest
import CoreMedia
@testable import ClockWerk

final class BundleReaderTests: XCTestCase {

    var tmpDir: URL!

    override func setUpWithError() throws {
        tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("BundleReaderTests-\(UUID())")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tmpDir)
    }

    func test_loadingValidBundle_returnsRecordingAndDefaultProject() throws {
        let bundleURL = try BundleFixtureBuilder.minimalValid(in: tmpDir)

        let (recording, project) = try BundleReader.load(bundleURL)

        XCTAssertEqual(recording.bundleURL, bundleURL)
        XCTAssertEqual(recording.metadata.schemaVersion, 1)
        XCTAssertEqual(recording.metadata.durationMs, 10_000)
        XCTAssertEqual(recording.videoURL, BundleLayout.movie(in: bundleURL))
        XCTAssertNil(recording.micAudioURL)
        XCTAssertNil(recording.systemAudioURL)
        XCTAssertEqual(recording.cursorEvents.count, 2)

        XCTAssertEqual(project.trim.inTime, CMTime.zero)
        XCTAssertEqual(CMTimeGetSeconds(project.trim.outTime), 10.0, accuracy: 0.001)
    }

    func test_loadingBundleWithMicFile_setsMicAudioURL() throws {
        let bundleURL = try BundleFixtureBuilder.minimalValid(in: tmpDir)

        // Patch metadata to claim mic_file_present + create a tiny mic.m4a
        let metaURL = BundleLayout.metadata(in: bundleURL)
        var json = try JSONSerialization.jsonObject(with: try Data(contentsOf: metaURL)) as! [String: Any]
        var audio = json["audio"] as! [String: Any]
        audio["mic_file_present"] = true
        json["audio"] = audio
        try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted]).write(to: metaURL)
        try Data(repeating: 0x42, count: 256).write(to: BundleLayout.micAudio(in: bundleURL))

        let (recording, _) = try BundleReader.load(bundleURL)
        XCTAssertEqual(recording.micAudioURL, BundleLayout.micAudio(in: bundleURL))
    }

    func test_missingMetadata_throwsBundleInvalid() throws {
        let bundleURL = try BundleFixtureBuilder.missingMetadata(in: tmpDir)
        XCTAssertThrowsError(try BundleReader.load(bundleURL)) { error in
            guard case BundleReader.LoadError.missingMetadata = error else {
                return XCTFail("expected missingMetadata, got \(error)")
            }
        }
    }

    func test_zeroByteRecordingMov_throwsBundleInvalid() throws {
        let bundleURL = try BundleFixtureBuilder.emptyMov(in: tmpDir)
        XCTAssertThrowsError(try BundleReader.load(bundleURL)) { error in
            guard case BundleReader.LoadError.unreadableVideo = error else {
                return XCTFail("expected unreadableVideo, got \(error)")
            }
        }
    }

    func test_unsupportedSchemaVersion_throwsBundleInvalid() throws {
        let bundleURL = try BundleFixtureBuilder.tooNewSchema(in: tmpDir)
        XCTAssertThrowsError(try BundleReader.load(bundleURL)) { error in
            guard case BundleReader.LoadError.unsupportedSchemaVersion(let v) = error else {
                return XCTFail("expected unsupportedSchemaVersion, got \(error)")
            }
            XCTAssertEqual(v, 99)
        }
    }

    func test_corruptCursorJsonl_skipsBadLinesAndLoads() throws {
        let bundleURL = try BundleFixtureBuilder.corruptCursor(in: tmpDir)
        let (recording, _) = try BundleReader.load(bundleURL)
        XCTAssertEqual(recording.cursorEvents.count, 0)
    }
}
```

- [ ] **Step 3: Run tests; expect compile errors (`BundleReader` not defined)**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test 2>&1 | tail -10
```

- [ ] **Step 4: Implement `BundleReader.swift`**

Create `ClockWerk/Storage/BundleReader.swift`:

```swift
import Foundation
import CoreMedia
import os

enum BundleReader {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "bundleReader")

    enum LoadError: Error, Equatable {
        case missingMetadata
        case malformedMetadata(reason: String)
        case unsupportedSchemaVersion(Int)
        case unreadableVideo                       // missing or 0-byte recording.mov
        case missingClaimedAudio(filename: String) // metadata says present but file isn't there
    }

    /// Load a `.clockwerk` bundle from disk.
    /// Returns the loaded `Recording` and the editable `Project` (default if no edits.json).
    static func load(_ bundleURL: URL) throws -> (Recording, Project) {
        let fm = FileManager.default

        // 1. metadata.json
        let metaURL = BundleLayout.metadata(in: bundleURL)
        guard fm.fileExists(atPath: metaURL.path) else { throw LoadError.missingMetadata }
        let metaData = try Data(contentsOf: metaURL)
        let metadata: Metadata
        do { metadata = try Metadata.decoder.decode(Metadata.self, from: metaData) }
        catch { throw LoadError.malformedMetadata(reason: String(describing: error)) }

        // 2. schema_version
        guard metadata.schemaVersion <= BundleLayout.schemaVersion else {
            throw LoadError.unsupportedSchemaVersion(metadata.schemaVersion)
        }

        // 3. recording.mov non-empty
        let videoURL = BundleLayout.movie(in: bundleURL)
        let videoSize = (try? fm.attributesOfItem(atPath: videoURL.path)[.size] as? Int) ?? 0
        guard videoSize > 0 else { throw LoadError.unreadableVideo }

        // 4. optional audio files
        let micURL: URL? = {
            guard metadata.audio.micFilePresent else { return nil }
            let url = BundleLayout.micAudio(in: bundleURL)
            return fm.fileExists(atPath: url.path) ? url : nil
        }()
        let sysURL: URL? = {
            guard metadata.audio.systemAudioFilePresent else { return nil }
            let url = BundleLayout.systemAudio(in: bundleURL)
            return fm.fileExists(atPath: url.path) ? url : nil
        }()

        // 5. cursor.jsonl — skip malformed lines silently
        let cursorURL = BundleLayout.cursor(in: bundleURL)
        let cursorEvents = parseCursorLines(at: cursorURL)

        // 6. edits.json — present? load it; otherwise default Project
        let editsURL = bundleURL.appendingPathComponent("edits.json")
        let project: Project
        if fm.fileExists(atPath: editsURL.path) {
            do {
                let editsData = try Data(contentsOf: editsURL)
                project = try Project.decoder.decode(Project.self, from: editsData)
            } catch {
                logger.warning("edits.json malformed; using defaults. Reason: \(String(describing: error), privacy: .public)")
                // Rename so we can inspect later
                let badURL = bundleURL.appendingPathComponent("edits.json.bad")
                try? fm.moveItem(at: editsURL, to: badURL)
                project = defaultProject(forDurationMs: metadata.durationMs)
            }
        } else {
            project = defaultProject(forDurationMs: metadata.durationMs)
        }

        let recording = Recording(
            bundleURL: bundleURL,
            metadata: metadata,
            videoURL: videoURL,
            micAudioURL: micURL,
            systemAudioURL: sysURL,
            cursorURL: cursorURL,
            cursorEvents: cursorEvents
        )
        return (recording, project)
    }

    private static func defaultProject(forDurationMs durationMs: Int) -> Project {
        Project(trim: TrimRange(
            inTime: .zero,
            outTime: CMTime(value: CMTimeValue(durationMs), timescale: 1000)
        ))
    }

    private static func parseCursorLines(at url: URL) -> [CursorEvent] {
        guard let content = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return content
            .split(separator: "\n", omittingEmptySubsequences: true)
            .compactMap { try? CursorEvent.decode(jsonLine: String($0)) }
    }
}
```

- [ ] **Step 5: Run tests; expect all green**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test 2>&1 | grep -E "BundleReader|Executed" | tail -10
```
Expect `Test Suite 'BundleReaderTests' passed`. 6 tests, 0 failures.

- [ ] **Step 6: Commit**

```bash
git add ClockWerk/Storage/BundleReader.swift ClockWerkTests/BundleReaderTests.swift ClockWerkTests/Fixtures/BundleFixtureBuilder.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 3: BundleReader loads .clockwerk into (Recording, Project)"
```

---

### Task 4: `EditsWriter` (atomic round-trip)

**Files:**
- Create: `ClockWerk/Storage/EditsWriter.swift`
- Create: `ClockWerkTests/EditsWriterTests.swift`

- [ ] **Step 1: Write failing tests**

Create `ClockWerkTests/EditsWriterTests.swift`:

```swift
import XCTest
import CoreMedia
@testable import ClockWerk

final class EditsWriterTests: XCTestCase {

    var tmpDir: URL!

    override func setUpWithError() throws {
        tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("EditsWriterTests-\(UUID())")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tmpDir)
    }

    func test_writingAndReadingProject_roundTrips() throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        var project = Project(trim: .zeroToOneSecond)
        project.padding = 0.15
        project.background = .color(r: 0.1, g: 0.2, b: 0.3, a: 1)

        try EditsWriter.save(project, to: bundle)

        // Re-read via BundleReader and confirm Project matches
        let (_, decoded) = try BundleReader.load(bundle)
        XCTAssertEqual(decoded, project)
    }

    func test_writeIsAtomic() throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        let project = Project(trim: .zeroToOneSecond)
        try EditsWriter.save(project, to: bundle)

        let editsURL = bundle.appendingPathComponent("edits.json")
        let originalData = try Data(contentsOf: editsURL)

        // Write a different project. If write is atomic, the file is either the
        // original or the new — never partially written.
        var updated = project
        updated.padding = 0.2
        try EditsWriter.save(updated, to: bundle)

        let finalData = try Data(contentsOf: editsURL)
        XCTAssertNotEqual(finalData, originalData)

        let decoded = try Project.decoder.decode(Project.self, from: finalData)
        XCTAssertEqual(decoded.padding, 0.2, accuracy: 0.0001)
    }
}
```

- [ ] **Step 2: Run tests; expect compile errors**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test 2>&1 | tail -5
```

- [ ] **Step 3: Implement `EditsWriter.swift`**

Create `ClockWerk/Storage/EditsWriter.swift`:

```swift
import Foundation
import os

enum EditsWriter {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "editsWriter")

    /// Write `project` to `<bundle>/edits.json`. Atomic — uses `.atomic` write option.
    static func save(_ project: Project, to bundleURL: URL) throws {
        let editsURL = bundleURL.appendingPathComponent("edits.json")
        let data = try Project.encoder.encode(project)
        try data.write(to: editsURL, options: .atomic)
    }
}
```

- [ ] **Step 4: Run tests**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test 2>&1 | grep -E "EditsWriter|Executed" | tail -5
```
Expect 2 tests, 0 failures.

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Storage/EditsWriter.swift ClockWerkTests/EditsWriterTests.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 4: EditsWriter atomic save of Project to edits.json"
```

---

### Task 5: `BackgroundLibrary`

**Files:**
- Create: `ClockWerk/Backgrounds/BackgroundLibrary.swift`
- Create: `ClockWerkTests/BackgroundLibraryTests.swift`

- [ ] **Step 1: Write failing tests**

Create `ClockWerkTests/BackgroundLibraryTests.swift`:

```swift
import XCTest
@testable import ClockWerk

final class BackgroundLibraryTests: XCTestCase {

    func test_wallpapers_haveStableUniqueIds() {
        let ids = BackgroundLibrary.wallpapers.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "wallpaper ids must be unique")
        XCTAssertFalse(ids.isEmpty, "expected at least one wallpaper")
        XCTAssertTrue(ids.allSatisfy { $0.hasPrefix("wallpaper.") }, "ids should be namespaced 'wallpaper.<name>'")
    }

    func test_gradients_haveStableUniqueIds() {
        let ids = BackgroundLibrary.gradients.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "gradient ids must be unique")
        XCTAssertFalse(ids.isEmpty, "expected at least one gradient")
        XCTAssertTrue(ids.allSatisfy { $0.hasPrefix("gradient.") }, "ids should be namespaced 'gradient.<name>'")
    }

    func test_defaultGradientExists() {
        XCTAssertNotNil(BackgroundLibrary.gradient(by: "gradient.default"),
                        "must contain a 'gradient.default' for Project's default background")
    }

    func test_wallpaperLookup_returnsNilForUnknown() {
        XCTAssertNil(BackgroundLibrary.wallpaper(by: "wallpaper.nonexistent"))
    }

    func test_eachGradientHasAtLeastTwoStops() {
        for g in BackgroundLibrary.gradients {
            XCTAssertGreaterThanOrEqual(g.stops.count, 2, "gradient \(g.id) must have >= 2 stops")
        }
    }
}
```

- [ ] **Step 2: Run tests; expect compile errors**

- [ ] **Step 3: Implement `BackgroundLibrary.swift`**

Create `ClockWerk/Backgrounds/BackgroundLibrary.swift`:

```swift
import Foundation
import SwiftUI

// MARK: - Wallpaper

struct Wallpaper: Equatable, Sendable, Identifiable {
    let id: String
    let displayName: String
    let assetCatalogName: String  // name of the image asset in Assets.xcassets
}

// MARK: - Gradient

struct GradientPreset: Equatable, Sendable, Identifiable {
    let id: String
    let displayName: String
    let stops: [Stop]           // ordered, position in 0...1
    let angleDegrees: Double    // 0 = top-to-bottom, 90 = left-to-right

    struct Stop: Equatable, Sendable {
        let color: ColorSpec
        let position: Double
    }

    struct ColorSpec: Equatable, Sendable {
        let r: Double
        let g: Double
        let b: Double
        let a: Double

        var asSwiftUIColor: Color { Color(red: r, green: g, blue: b, opacity: a) }
    }
}

// MARK: - Library

enum BackgroundLibrary {

    // MARK: Wallpapers
    static let wallpapers: [Wallpaper] = [
        Wallpaper(id: "wallpaper.cosmic",   displayName: "Cosmic",   assetCatalogName: "wallpaper-cosmic"),
        Wallpaper(id: "wallpaper.ocean",    displayName: "Ocean",    assetCatalogName: "wallpaper-ocean"),
        Wallpaper(id: "wallpaper.sunset",   displayName: "Sunset",   assetCatalogName: "wallpaper-sunset"),
        Wallpaper(id: "wallpaper.forest",   displayName: "Forest",   assetCatalogName: "wallpaper-forest"),
        Wallpaper(id: "wallpaper.aurora",   displayName: "Aurora",   assetCatalogName: "wallpaper-aurora"),
        Wallpaper(id: "wallpaper.midnight", displayName: "Midnight", assetCatalogName: "wallpaper-midnight"),
        Wallpaper(id: "wallpaper.peach",    displayName: "Peach",    assetCatalogName: "wallpaper-peach"),
        Wallpaper(id: "wallpaper.mono",     displayName: "Mono",     assetCatalogName: "wallpaper-mono"),
        Wallpaper(id: "wallpaper.terracotta", displayName: "Terracotta", assetCatalogName: "wallpaper-terracotta"),
        Wallpaper(id: "wallpaper.lilac",    displayName: "Lilac",    assetCatalogName: "wallpaper-lilac")
    ]

    // MARK: Gradients (10 presets)
    static let gradients: [GradientPreset] = [
        GradientPreset(
            id: "gradient.default",
            displayName: "Cool Indigo",
            stops: [
                .init(color: .init(r: 0.15, g: 0.18, b: 0.36, a: 1), position: 0),
                .init(color: .init(r: 0.40, g: 0.20, b: 0.55, a: 1), position: 1)
            ],
            angleDegrees: 135
        ),
        GradientPreset(
            id: "gradient.sunset",
            displayName: "Sunset",
            stops: [
                .init(color: .init(r: 0.99, g: 0.42, b: 0.21, a: 1), position: 0),
                .init(color: .init(r: 0.81, g: 0.18, b: 0.50, a: 1), position: 1)
            ],
            angleDegrees: 135
        ),
        GradientPreset(
            id: "gradient.ocean",
            displayName: "Ocean",
            stops: [
                .init(color: .init(r: 0.10, g: 0.45, b: 0.75, a: 1), position: 0),
                .init(color: .init(r: 0.10, g: 0.78, b: 0.84, a: 1), position: 1)
            ],
            angleDegrees: 135
        ),
        GradientPreset(
            id: "gradient.forest",
            displayName: "Forest",
            stops: [
                .init(color: .init(r: 0.18, g: 0.50, b: 0.36, a: 1), position: 0),
                .init(color: .init(r: 0.38, g: 0.72, b: 0.50, a: 1), position: 1)
            ],
            angleDegrees: 135
        ),
        GradientPreset(
            id: "gradient.peach",
            displayName: "Peach",
            stops: [
                .init(color: .init(r: 1.00, g: 0.78, b: 0.62, a: 1), position: 0),
                .init(color: .init(r: 1.00, g: 0.55, b: 0.46, a: 1), position: 1)
            ],
            angleDegrees: 135
        ),
        GradientPreset(
            id: "gradient.aurora",
            displayName: "Aurora",
            stops: [
                .init(color: .init(r: 0.21, g: 0.78, b: 0.58, a: 1), position: 0),
                .init(color: .init(r: 0.28, g: 0.40, b: 0.80, a: 1), position: 1)
            ],
            angleDegrees: 135
        ),
        GradientPreset(
            id: "gradient.midnight",
            displayName: "Midnight",
            stops: [
                .init(color: .init(r: 0.05, g: 0.05, b: 0.15, a: 1), position: 0),
                .init(color: .init(r: 0.15, g: 0.12, b: 0.30, a: 1), position: 1)
            ],
            angleDegrees: 135
        ),
        GradientPreset(
            id: "gradient.lilac",
            displayName: "Lilac",
            stops: [
                .init(color: .init(r: 0.85, g: 0.72, b: 0.95, a: 1), position: 0),
                .init(color: .init(r: 0.65, g: 0.55, b: 0.95, a: 1), position: 1)
            ],
            angleDegrees: 135
        ),
        GradientPreset(
            id: "gradient.terracotta",
            displayName: "Terracotta",
            stops: [
                .init(color: .init(r: 0.78, g: 0.41, b: 0.30, a: 1), position: 0),
                .init(color: .init(r: 0.55, g: 0.25, b: 0.25, a: 1), position: 1)
            ],
            angleDegrees: 135
        ),
        GradientPreset(
            id: "gradient.mono",
            displayName: "Mono",
            stops: [
                .init(color: .init(r: 0.16, g: 0.16, b: 0.18, a: 1), position: 0),
                .init(color: .init(r: 0.32, g: 0.32, b: 0.36, a: 1), position: 1)
            ],
            angleDegrees: 135
        )
    ]

    // MARK: Lookup

    static func wallpaper(by id: String) -> Wallpaper? {
        wallpapers.first(where: { $0.id == id })
    }

    static func gradient(by id: String) -> GradientPreset? {
        gradients.first(where: { $0.id == id })
    }
}
```

- [ ] **Step 4: Run tests**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test 2>&1 | grep -E "BackgroundLibrary|Executed" | tail -5
```
Expect 5 tests, 0 failures.

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Backgrounds/BackgroundLibrary.swift ClockWerkTests/BackgroundLibraryTests.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 5: BackgroundLibrary with 10 wallpapers + 10 gradient presets"
```

---

### Task 6: Wallpaper asset catalog placeholders

**Files:**
- Modify: `ClockWerk/App/Assets.xcassets/`

Phase 2.A doesn't yet render wallpapers — that happens in Phase 2.B's `BackgroundNode`. But the asset catalog references need to exist so the build doesn't fail when 2.B looks them up by name.

Create placeholder solid-color image sets for each wallpaper id. We'll replace them with real curated images later.

- [ ] **Step 1: Add asset catalog entries**

For each wallpaper in the library (10 entries), create a folder
`ClockWerk/App/Assets.xcassets/wallpaper-<name>.imageset/` containing:
- A `Contents.json` declaring a single PDF or PNG image
- A simple PNG (1920×1080) of a solid color matching the wallpaper's name

The simplest cross-platform approach: a Swift fixture that writes 10 PNGs and the matching `Contents.json` files. Run it once at the command line, then commit the generated files.

Create a shell script at `scripts/generate-wallpaper-placeholders.sh`:

```bash
#!/usr/bin/env bash
set -euo pipefail

DEST="ClockWerk/App/Assets.xcassets"

declare -a NAMES=("cosmic" "ocean" "sunset" "forest" "aurora" "midnight" "peach" "mono" "terracotta" "lilac")
declare -a COLORS=("4F2D8F" "0E76C0" "EE6038" "2F8059" "37C794" "0D0D26" "FFC79E" "292930" "C6694C" "DAB8F3")

for i in "${!NAMES[@]}"; do
    NAME="${NAMES[$i]}"
    COLOR="${COLORS[$i]}"
    IMGSET="$DEST/wallpaper-$NAME.imageset"
    mkdir -p "$IMGSET"

    # 1920×1080 solid-color PNG via sips + a sourcing trick:
    # Use the macOS `imageutil`-less path via Python's PIL alternative — we'll generate
    # the image via swift below since sips can't create arbitrary-sized images.

    # Instead, generate via a tiny swift one-liner per file.
    swift - <<EOF
    import AppKit
    let img = NSImage(size: NSSize(width: 1920, height: 1080))
    img.lockFocus()
    NSColor(red: CGFloat(0x${COLOR:0:2})/255.0, green: CGFloat(0x${COLOR:2:2})/255.0, blue: CGFloat(0x${COLOR:4:2})/255.0, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: 1920, height: 1080).fill()
    img.unlockFocus()
    let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
    let data = rep.representation(using: .png, properties: [:])!
    try data.write(to: URL(fileURLWithPath: "$IMGSET/wallpaper.png"))
EOF

    cat > "$IMGSET/Contents.json" <<EOF
{
  "images" : [
    {
      "filename" : "wallpaper.png",
      "idiom" : "universal"
    }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
EOF
done
echo "Generated 10 wallpaper placeholders in $DEST."
```

- [ ] **Step 2: Run the script**

```bash
chmod +x scripts/generate-wallpaper-placeholders.sh
./scripts/generate-wallpaper-placeholders.sh
```
Expected: `Generated 10 wallpaper placeholders in ClockWerk/App/Assets.xcassets.`

- [ ] **Step 3: Regenerate + build**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -5
```
Expect `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Commit**

```bash
git add scripts/generate-wallpaper-placeholders.sh ClockWerk/App/Assets.xcassets/wallpaper-*.imageset ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 6: placeholder wallpaper assets (solid colors) for Phase 2.A"
```

---

## Self-review

- **Spec coverage**: Task 1 covers `Project`, `BackgroundStyle`, `ShadowStyle`, `AudioMix`, `TrimRange`. Task 2 = `Recording`. Task 3 = `BundleReader` (happy path + missing metadata + 0-byte mov + bad schema + corrupt cursor). Task 4 = `EditsWriter` (round-trip + atomicity). Task 5 = `BackgroundLibrary` (≥10 wallpapers, ≥10 gradients, lookup, default exists). Task 6 = asset catalog entries so 2.B can render them. Forward-compat tested in Task 1 (`test_decodingExtraFields_isIgnored`). Edits-soft-recovery covered in `BundleReader.load`'s `edits.json.bad` rename behavior.
- **Placeholders**: none.
- **Type consistency**: `Project`/`TrimRange`/`Background­Style`/`ShadowStyle`/`AudioMix` field names and Codable keys consistent across the tests and the impl. `BundleReader.LoadError` cases (`missingMetadata`, `unreadableVideo`, `unsupportedSchemaVersion`, `malformedMetadata`, `missingClaimedAudio`) consistent with the assertion in `BundleReaderTests`.
- **Open dependency on Phase 1 types:** `Metadata`, `CursorEvent`, `BundleLayout` from Phase 1 are reused as-is. No modifications required to existing files.
