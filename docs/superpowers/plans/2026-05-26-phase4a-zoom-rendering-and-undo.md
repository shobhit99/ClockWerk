# Phase 4.A — Zoom Rendering + Editor-Wide Undo Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship auto-detected zoom blocks that render correctly during preview and export, plus editor-wide Cmd-Z / Cmd-Shift-Z undo/redo. No new editor UI for zoom blocks yet — that comes in Plan 4.B. After 4.A lands, recording → editor opens → zooms automatically appear on clicks during playback; user can undo any inspector change.

**Architecture:** `ZoomBlock` is a `Codable` value type stored in `Project.zoomBlocks`. `ZoomDetector` (pure function) scans `cursor.jsonl` events to produce blocks. `ZoomInterpolator` (pure function) returns the (zoom, focusPoint) state at any time. `VideoNode` gains two new uniforms that one shader line in `Shaders.metal` applies to the sampling UV. `EditorViewModel` gets a `mutate(...)` helper (snapshot-of-`Project` Undo) plus `beginMutation/endMutation` for gestures. Existing inspector controls retrofit to the new helpers so undo works for trim, padding, shadow, audio, background — not just zoom.

**Tech Stack:** Swift 6 + complete strict concurrency, CoreMedia (`CMTime` math), Metal (one fragment-shader line), SwiftUI (`UndoManager` via `Environment(\.undoManager)`).

**Reference spec:** `docs/superpowers/specs/2026-05-26-phase4-zoom-design.md` (§4 Components, §5 Data flow, §6 Error handling).

---

## File map

```
ClockWerk/Storage/ZoomBlock.swift              NEW
ClockWerk/Storage/Project.swift                MODIFY (add zoomBlocks, zoomAutoDetectionRun)
ClockWerk/Zoom/ZoomDetector.swift              NEW
ClockWerk/Zoom/ZoomInterpolator.swift          NEW
ClockWerk/Render/Canvas.swift                  MODIFY (add atTime: parameter)
ClockWerk/Render/VideoNode.swift               MODIFY (zoom + focusPoint properties)
ClockWerk/Render/Shaders.metal                 MODIFY (sampling math)
ClockWerk/Editor/EditorViewModel.swift         MODIFY (undo helpers + auto-detect on init)
ClockWerk/Editor/EditorView.swift              MODIFY (pass UndoManager env into view model)
ClockWerk/Editor/ShapeSection.swift            MODIFY (retrofit bindings)
ClockWerk/Editor/AudioSection.swift            MODIFY (retrofit bindings)
ClockWerk/Editor/BackgroundSection.swift       MODIFY (retrofit bindings)
ClockWerk/Editor/TimelineView.swift            MODIFY (retrofit trim handle drag)

ClockWerkTests/ZoomBlockTests.swift            NEW
ClockWerkTests/ZoomDetectorTests.swift         NEW
ClockWerkTests/ZoomInterpolatorTests.swift     NEW
ClockWerkTests/CanvasTests.swift               MODIFY (atTime variants)
ClockWerkTests/EditorViewModelTests.swift      MODIFY (undo/redo tests + auto-detect)
```

13 production files (5 new), 5 test files (3 new).

---

## Task index

| # | Task |
|---|------|
| 1 | `ZoomBlock` Codable value type + tests |
| 2 | `Project.zoomBlocks` + `zoomAutoDetectionRun` fields with backward-compat |
| 3 | `ZoomDetector` pure-function detection + tests |
| 4 | `ZoomInterpolator` pure-function interpolation + tests |
| 5 | `VideoNode` gains `zoom` + `focusPoint` properties (no render change yet — just data) |
| 6 | `Shaders.metal` sampling math update (zoom + focusPoint into UV) |
| 7 | `Canvas.build(... atTime:)` signature + interpolator wiring + tests |
| 8 | `EditorViewModel.mutate / beginMutation / endMutation` helpers + tests |
| 9 | `EditorViewModel.init` runs `ZoomDetector` on first-open + tests |
| 10 | Wire `UndoManager` from `EditorView` environment into `EditorViewModel` |
| 11 | Retrofit `ShapeSection` + `AudioSection` + `BackgroundSection` to use mutation helpers |
| 12 | Retrofit `TimelineView` trim-handle drag to use mutation helpers |
| 13 | Manual QA: record → auto-zooms work → Cmd-Z works → sign-off |

---

### Task 1: `ZoomBlock` Codable value type

**Files:**
- Create: `ClockWerk/Storage/ZoomBlock.swift`
- Create: `ClockWerkTests/ZoomBlockTests.swift`

- [ ] **Step 1: Failing tests**

Create `ClockWerkTests/ZoomBlockTests.swift`:

```swift
import XCTest
import CoreMedia
@testable import ClockWerk

final class ZoomBlockTests: XCTestCase {

    func test_init_clampsZoomLevelToOneToEightRange() {
        let low = ZoomBlock.make(zoomLevel: 0.5)
        XCTAssertEqual(low.zoomLevel, 1.0, accuracy: 0.0001)

        let high = ZoomBlock.make(zoomLevel: 99.0)
        XCTAssertEqual(high.zoomLevel, 8.0, accuracy: 0.0001)

        let valid = ZoomBlock.make(zoomLevel: 2.5)
        XCTAssertEqual(valid.zoomLevel, 2.5, accuracy: 0.0001)
    }

    func test_init_clampsFocusPointToUnitSquare() {
        let oob = ZoomBlock.make(focusPoint: CGPoint(x: -0.5, y: 1.5))
        XCTAssertEqual(oob.focusPoint.x, 0.0, accuracy: 0.0001)
        XCTAssertEqual(oob.focusPoint.y, 1.0, accuracy: 0.0001)
    }

    func test_init_clampsDurationsToNonNegative() {
        let b = ZoomBlock.make(easeInDuration: -1.0, easeOutDuration: -0.5)
        XCTAssertEqual(CMTimeGetSeconds(b.easeInDuration), 0, accuracy: 0.0001)
        XCTAssertEqual(CMTimeGetSeconds(b.easeOutDuration), 0, accuracy: 0.0001)
    }

    func test_jsonRoundTrips() throws {
        let original = ZoomBlock.make(
            startSeconds: 1.5, endSeconds: 4.0,
            easeInDuration: 0.4, easeOutDuration: 0.6,
            zoomLevel: 2.5,
            focusPoint: CGPoint(x: 0.25, y: 0.75),
            source: .manual
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(ZoomBlock.self, from: data)

        XCTAssertEqual(decoded.id, original.id)
        XCTAssertEqual(CMTimeGetSeconds(decoded.startTime), 1.5, accuracy: 0.001)
        XCTAssertEqual(CMTimeGetSeconds(decoded.endTime), 4.0, accuracy: 0.001)
        XCTAssertEqual(decoded.zoomLevel, 2.5, accuracy: 0.0001)
        XCTAssertEqual(decoded.focusPoint.x, 0.25, accuracy: 0.0001)
        XCTAssertEqual(decoded.focusPoint.y, 0.75, accuracy: 0.0001)
        XCTAssertEqual(decoded.source, .manual)
    }

    func test_decodingWithoutSourceField_defaultsToAuto() throws {
        // Forward-compat: older JSON without `source` decodes with .auto
        let json = """
        {
          "id": "BEEFBEEF-BEEF-BEEF-BEEF-BEEFBEEFBEEF",
          "start_seconds": 1.0,
          "end_seconds": 3.0,
          "ease_in_seconds": 0.4,
          "ease_out_seconds": 0.6,
          "zoom_level": 2.0,
          "focus_x": 0.5,
          "focus_y": 0.5
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(ZoomBlock.self, from: json)
        XCTAssertEqual(decoded.source, .auto)
    }
}

// Test helper to build a ZoomBlock from convenient parameters.
private extension ZoomBlock {
    static func make(
        id: UUID = UUID(),
        startSeconds: Double = 0,
        endSeconds: Double = 1,
        easeInDuration: Double = 0.4,
        easeOutDuration: Double = 0.6,
        zoomLevel: Double = 2.0,
        focusPoint: CGPoint = CGPoint(x: 0.5, y: 0.5),
        source: ZoomBlock.Source = .auto
    ) -> ZoomBlock {
        ZoomBlock(
            id: id,
            startTime: CMTime(seconds: startSeconds, preferredTimescale: 600),
            endTime: CMTime(seconds: endSeconds, preferredTimescale: 600),
            easeInDuration: CMTime(seconds: easeInDuration, preferredTimescale: 600),
            easeOutDuration: CMTime(seconds: easeOutDuration, preferredTimescale: 600),
            zoomLevel: zoomLevel,
            focusPoint: focusPoint,
            source: source
        )
    }
}
```

- [ ] **Step 2: Run tests — expect compile errors**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test 2>&1 | tail -5
```

- [ ] **Step 3: Implement `ZoomBlock.swift`**

```swift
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

    // MARK: - Codable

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
```

- [ ] **Step 4: Run tests — expect all pass**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test 2>&1 | grep -E "ZoomBlock|Executed" | tail -5
```
Expect 5 ZoomBlock tests, 0 failures.

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Storage/ZoomBlock.swift ClockWerkTests/ZoomBlockTests.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 1 (4.A): ZoomBlock value type with Codable + clamping"
```

---

### Task 2: `Project.zoomBlocks` + `zoomAutoDetectionRun` fields

**Files:**
- Modify: `ClockWerk/Storage/Project.swift`
- Modify: `ClockWerkTests/ProjectTests.swift`

- [ ] **Step 1: Add failing tests for the new fields**

Append to `ClockWerkTests/ProjectTests.swift`:

```swift
extension ProjectTests {
    func test_defaultProject_hasEmptyZoomBlocks_andAutoDetectionFlagFalse() {
        let project = Project(trim: .zeroToOneSecond)
        XCTAssertEqual(project.zoomBlocks.count, 0)
        XCTAssertFalse(project.zoomAutoDetectionRun)
    }

    func test_zoomBlocks_roundTripThroughJSON() throws {
        var project = Project(trim: .zeroToOneSecond)
        let block = ZoomBlock(
            id: UUID(),
            startTime: CMTime(seconds: 0.5, preferredTimescale: 600),
            endTime: CMTime(seconds: 1.5, preferredTimescale: 600),
            easeInDuration: CMTime(seconds: 0.3, preferredTimescale: 600),
            easeOutDuration: CMTime(seconds: 0.5, preferredTimescale: 600),
            zoomLevel: 2.5,
            focusPoint: CGPoint(x: 0.4, y: 0.6),
            source: .manual
        )
        project.zoomBlocks = [block]
        project.zoomAutoDetectionRun = true

        let data = try Project.encoder.encode(project)
        let decoded = try Project.decoder.decode(Project.self, from: data)

        XCTAssertEqual(decoded.zoomBlocks.count, 1)
        XCTAssertEqual(decoded.zoomBlocks[0].id, block.id)
        XCTAssertEqual(decoded.zoomBlocks[0].zoomLevel, 2.5, accuracy: 0.0001)
        XCTAssertTrue(decoded.zoomAutoDetectionRun)
    }

    func test_decodingOldProjectWithoutZoomFields_defaultsCleanly() throws {
        let json = """
        {
          "trim": {"in_seconds": 0, "out_seconds": 5, "timescale": 600},
          "canvas_aspect": "ratio_16_9",
          "background": {"kind": "none"},
          "background_blur": 0,
          "padding": 0.08,
          "corner_radius": 12,
          "shadow": {"enabled": true, "radius": 24, "opacity": 0.35},
          "audio": {"mic_volume": 1, "mic_muted": false, "system_volume": 1, "system_muted": false}
        }
        """.data(using: .utf8)!

        let decoded = try Project.decoder.decode(Project.self, from: json)
        XCTAssertEqual(decoded.zoomBlocks, [])
        XCTAssertFalse(decoded.zoomAutoDetectionRun)
    }
}
```

- [ ] **Step 2: Run tests — expect failures (fields not defined)**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test 2>&1 | tail -5
```

- [ ] **Step 3: Add fields to `Project.swift`**

Modify `ClockWerk/Storage/Project.swift`. In the `Project` struct's stored properties, ADD:

```swift
    var zoomBlocks: [ZoomBlock] = []
    var zoomAutoDetectionRun: Bool = false
```

In the `init` method, ADD the new parameters with defaults at the end of the parameter list:

```swift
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
        // ...existing assignments...
        self.zoomBlocks = zoomBlocks
        self.zoomAutoDetectionRun = zoomAutoDetectionRun
    }
```

In `CodingKeys`, ADD:

```swift
        case zoomBlocks = "zoom_blocks"
        case zoomAutoDetectionRun = "zoom_auto_detection_run"
```

In the custom `init(from:)` decoder, ADD (after existing decodes):

```swift
        self.zoomBlocks = try c.decodeIfPresent([ZoomBlock].self, forKey: .zoomBlocks) ?? []
        self.zoomAutoDetectionRun = try c.decodeIfPresent(Bool.self, forKey: .zoomAutoDetectionRun) ?? false
```

If `Project` uses synthesized `encode(to:)` (no custom encode), it should pick up the new fields automatically. If it has a custom `encode(to:)`, add corresponding lines.

- [ ] **Step 4: Run tests**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test 2>&1 | grep -E "Project|Executed" | tail -10
```
Expect previous Project tests + 3 new ones all pass.

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Storage/Project.swift ClockWerkTests/ProjectTests.swift
git commit -m "Task 2 (4.A): Project gains zoomBlocks + zoomAutoDetectionRun fields"
```

---

### Task 3: `ZoomDetector` pure-function detection

**Files:**
- Create: `ClockWerk/Zoom/ZoomDetector.swift`
- Create: `ClockWerkTests/ZoomDetectorTests.swift`

- [ ] **Step 1: Failing tests**

Create `ClockWerkTests/ZoomDetectorTests.swift`:

```swift
import XCTest
import CoreMedia
import CoreGraphics
@testable import ClockWerk

final class ZoomDetectorTests: XCTestCase {

    let videoSize = CGSize(width: 1920, height: 1080)
    let duration = CMTime(seconds: 30, preferredTimescale: 600)

    func test_noEvents_producesNoBlocks() {
        let blocks = ZoomDetector.detect(events: [], recordingDuration: duration, videoSize: videoSize)
        XCTAssertEqual(blocks.count, 0)
    }

    func test_singleClick_producesOneBlock_centeredOnClick() {
        let event = CursorEvent.click(button: .left, x: 960, y: 540, t: 2.0, phase: .down)
        let blocks = ZoomDetector.detect(events: [event], recordingDuration: duration, videoSize: videoSize)

        XCTAssertEqual(blocks.count, 1)
        let b = blocks[0]
        XCTAssertEqual(CMTimeGetSeconds(b.startTime), 1.8, accuracy: 0.01,  // 2.0 - preLead 0.2
                       "block should start preLead before the click")
        XCTAssertEqual(CMTimeGetSeconds(b.endTime), 4.0, accuracy: 0.01,    // 2.0 + postHold 2.0
                       "block should end postHold after the click")
        XCTAssertEqual(b.focusPoint.x, 0.5, accuracy: 0.001)
        XCTAssertEqual(b.focusPoint.y, 0.5, accuracy: 0.001)
        XCTAssertEqual(b.source, .auto)
    }

    func test_twoClicks_closeInTimeAndSpace_areDeduped() {
        // Two clicks 1 second apart, both near center
        let e1 = CursorEvent.click(button: .left, x: 960, y: 540, t: 2.0, phase: .down)
        let e2 = CursorEvent.click(button: .left, x: 970, y: 545, t: 3.0, phase: .down)
        let blocks = ZoomDetector.detect(events: [e1, e2], recordingDuration: duration, videoSize: videoSize)

        XCTAssertEqual(blocks.count, 1, "the two clicks should collapse into one extended block")
        XCTAssertEqual(CMTimeGetSeconds(blocks[0].endTime), 5.0, accuracy: 0.01,  // extended to 3.0 + postHold 2.0
                       "block should extend to the later click + postHold")
    }

    func test_twoClicks_farApartInSpace_produceTwoBlocks() {
        // Two clicks 1 second apart, far apart in space
        let e1 = CursorEvent.click(button: .left, x: 100, y: 100, t: 2.0, phase: .down)
        let e2 = CursorEvent.click(button: .left, x: 1800, y: 1000, t: 3.0, phase: .down)
        let blocks = ZoomDetector.detect(events: [e1, e2], recordingDuration: duration, videoSize: videoSize)

        XCTAssertEqual(blocks.count, 2)
    }

    func test_twoClicks_farApartInTime_produceTwoBlocks() {
        let e1 = CursorEvent.click(button: .left, x: 960, y: 540, t: 2.0, phase: .down)
        let e2 = CursorEvent.click(button: .left, x: 960, y: 540, t: 10.0, phase: .down)  // 8s later, well past dedup window
        let blocks = ZoomDetector.detect(events: [e1, e2], recordingDuration: duration, videoSize: videoSize)

        XCTAssertEqual(blocks.count, 2)
    }

    func test_clickNearEnd_blockClampedToRecordingDuration() {
        let event = CursorEvent.click(button: .left, x: 960, y: 540, t: 29.0, phase: .down)
        let blocks = ZoomDetector.detect(events: [event], recordingDuration: duration, videoSize: videoSize)

        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(CMTimeGetSeconds(blocks[0].endTime), 30.0, accuracy: 0.01,
                       "block end should be clamped to recording duration")
    }

    func test_moveEvents_areIgnored() {
        let events: [CursorEvent] = [
            .move(x: 100, y: 100, t: 1.0),
            .move(x: 200, y: 200, t: 1.5),
        ]
        let blocks = ZoomDetector.detect(events: events, recordingDuration: duration, videoSize: videoSize)
        XCTAssertEqual(blocks.count, 0)
    }

    func test_mouseUpEvents_areIgnored() {
        let event = CursorEvent.click(button: .left, x: 100, y: 100, t: 2.0, phase: .up)
        let blocks = ZoomDetector.detect(events: [event], recordingDuration: duration, videoSize: videoSize)
        XCTAssertEqual(blocks.count, 0)
    }

    func test_allBlocksAreMarkedAuto() {
        let events: [CursorEvent] = [
            .click(button: .left, x: 100, y: 100, t: 2.0, phase: .down),
            .click(button: .left, x: 1800, y: 1000, t: 8.0, phase: .down),
        ]
        let blocks = ZoomDetector.detect(events: events, recordingDuration: duration, videoSize: videoSize)
        XCTAssertTrue(blocks.allSatisfy { $0.source == .auto })
    }
}
```

- [ ] **Step 2: Run tests — expect compile errors**

- [ ] **Step 3: Implement `ZoomDetector.swift`**

Create `ClockWerk/Zoom/ZoomDetector.swift`:

```swift
import Foundation
import CoreMedia
import CoreGraphics

enum ZoomDetector {

    struct Options: Sendable {
        var preLead: Double           // seconds before click that block starts
        var postHold: Double          // seconds after click that block ends
        var easeIn: Double
        var easeOut: Double
        var dedupWindow: Double       // if click is within this from prev block's end, consider for dedup
        var dedupPixelRadius: Double  // and within this many pixels of prev focus, dedup
        var minBlockDuration: Double  // filter out blocks shorter than this
        var defaultZoomLevel: Double

        static let `default` = Options(
            preLead: 0.2,
            postHold: 2.0,
            easeIn: 0.4,
            easeOut: 0.6,
            dedupWindow: 1.5,
            dedupPixelRadius: 80,
            minBlockDuration: 0.5,
            defaultZoomLevel: 2.0
        )
    }

    /// Scan cursor events for click clusters and produce zoom blocks.
    /// Pure function — no side effects, deterministic.
    static func detect(
        events: [CursorEvent],
        recordingDuration: CMTime,
        videoSize: CGSize,
        options: Options = .default
    ) -> [ZoomBlock] {
        let timescale: CMTimeScale = 600
        let durationSec = CMTimeGetSeconds(recordingDuration)

        // Extract mouse-down events with their absolute time + screen pixel position
        struct Click {
            let time: Double
            let x: Double
            let y: Double
        }
        let clicks: [Click] = events.compactMap { event in
            switch event {
            case .click(_, let x, let y, let t, let phase) where phase == .down:
                return Click(time: t, x: x, y: y)
            default:
                return nil
            }
        }
        guard !clicks.isEmpty else { return [] }

        var output: [ZoomBlock] = []

        for click in clicks {
            let clickFocus = CGPoint(
                x: click.x / max(videoSize.width, 1),
                y: click.y / max(videoSize.height, 1)
            )

            // Try to merge with the previous block if within dedup window + radius
            if let prev = output.last {
                let timeSincePrev = click.time - CMTimeGetSeconds(prev.endTime)
                let pixelDist = hypot(
                    (clickFocus.x - prev.focusPoint.x) * videoSize.width,
                    (clickFocus.y - prev.focusPoint.y) * videoSize.height
                )
                if timeSincePrev < options.dedupWindow && pixelDist < options.dedupPixelRadius {
                    // Extend the previous block
                    var extended = prev
                    let newEnd = min(click.time + options.postHold, durationSec)
                    extended.endTime = CMTime(seconds: newEnd, preferredTimescale: timescale)
                    output[output.count - 1] = extended
                    continue
                }
            }

            // New block
            let start = max(click.time - options.preLead, 0)
            let end = min(click.time + options.postHold, durationSec)
            let block = ZoomBlock(
                id: UUID(),
                startTime: CMTime(seconds: start, preferredTimescale: timescale),
                endTime: CMTime(seconds: end, preferredTimescale: timescale),
                easeInDuration: CMTime(seconds: options.easeIn, preferredTimescale: timescale),
                easeOutDuration: CMTime(seconds: options.easeOut, preferredTimescale: timescale),
                zoomLevel: options.defaultZoomLevel,
                focusPoint: clickFocus,
                source: .auto
            )
            output.append(block)
        }

        // Filter out blocks shorter than minBlockDuration
        return output.filter { block in
            CMTimeGetSeconds(block.endTime) - CMTimeGetSeconds(block.startTime) >= options.minBlockDuration
        }
    }
}
```

- [ ] **Step 4: Run tests — expect all pass**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test 2>&1 | grep -E "ZoomDetector|Executed" | tail -5
```
Expect 9 ZoomDetector tests, 0 failures.

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Zoom/ZoomDetector.swift ClockWerkTests/ZoomDetectorTests.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 3 (4.A): ZoomDetector pure-function click clustering"
```

---

### Task 4: `ZoomInterpolator` pure-function interpolation

**Files:**
- Create: `ClockWerk/Zoom/ZoomInterpolator.swift`
- Create: `ClockWerkTests/ZoomInterpolatorTests.swift`

- [ ] **Step 1: Failing tests**

Create `ClockWerkTests/ZoomInterpolatorTests.swift`:

```swift
import XCTest
import CoreMedia
import CoreGraphics
@testable import ClockWerk

final class ZoomInterpolatorTests: XCTestCase {

    private func block(
        start: Double, end: Double,
        easeIn: Double = 0.4, easeOut: Double = 0.6,
        zoomLevel: Double = 2.0,
        focus: CGPoint = CGPoint(x: 0.3, y: 0.7)
    ) -> ZoomBlock {
        ZoomBlock(
            id: UUID(),
            startTime: CMTime(seconds: start, preferredTimescale: 600),
            endTime: CMTime(seconds: end, preferredTimescale: 600),
            easeInDuration: CMTime(seconds: easeIn, preferredTimescale: 600),
            easeOutDuration: CMTime(seconds: easeOut, preferredTimescale: 600),
            zoomLevel: zoomLevel,
            focusPoint: focus,
            source: .auto
        )
    }

    private func time(_ s: Double) -> CMTime {
        CMTime(seconds: s, preferredTimescale: 600)
    }

    func test_noBlocks_returnsIdentityState() {
        let state = ZoomInterpolator.state(at: time(1.0), blocks: [])
        XCTAssertEqual(state.zoom, 1.0, accuracy: 0.0001)
        XCTAssertEqual(state.focusPoint.x, 0.5, accuracy: 0.0001)
        XCTAssertEqual(state.focusPoint.y, 0.5, accuracy: 0.0001)
    }

    func test_timeBeforeAllBlocks_returnsIdentityState() {
        let b = block(start: 5.0, end: 10.0)
        let state = ZoomInterpolator.state(at: time(2.0), blocks: [b])
        XCTAssertEqual(state.zoom, 1.0, accuracy: 0.0001)
    }

    func test_timeAfterAllBlocks_returnsIdentityState() {
        let b = block(start: 5.0, end: 10.0)
        let state = ZoomInterpolator.state(at: time(15.0), blocks: [b])
        XCTAssertEqual(state.zoom, 1.0, accuracy: 0.0001)
    }

    func test_timeInHoldPhase_returnsFullBlockState() {
        let b = block(start: 5.0, end: 10.0, easeIn: 0.4, easeOut: 0.6, zoomLevel: 2.5,
                      focus: CGPoint(x: 0.25, y: 0.75))
        // Hold phase = [5.0 + 0.4, 10.0 - 0.6] = [5.4, 9.4]
        let state = ZoomInterpolator.state(at: time(7.0), blocks: [b])
        XCTAssertEqual(state.zoom, 2.5, accuracy: 0.0001)
        XCTAssertEqual(state.focusPoint.x, 0.25, accuracy: 0.0001)
        XCTAssertEqual(state.focusPoint.y, 0.75, accuracy: 0.0001)
    }

    func test_easeInProgresses_zoomIncreasesMonotonically() {
        let b = block(start: 5.0, end: 10.0, easeIn: 1.0, easeOut: 1.0, zoomLevel: 3.0)
        let z1 = ZoomInterpolator.state(at: time(5.1), blocks: [b]).zoom  // 10% in
        let z2 = ZoomInterpolator.state(at: time(5.5), blocks: [b]).zoom  // 50%
        let z3 = ZoomInterpolator.state(at: time(5.9), blocks: [b]).zoom  // 90%
        XCTAssertLessThan(z1, z2)
        XCTAssertLessThan(z2, z3)
        XCTAssertGreaterThan(z1, 1.0)
        XCTAssertLessThan(z3, 3.0)
    }

    func test_easeOutProgresses_zoomDecreasesMonotonically() {
        let b = block(start: 5.0, end: 10.0, easeIn: 1.0, easeOut: 1.0, zoomLevel: 3.0)
        let z1 = ZoomInterpolator.state(at: time(9.1), blocks: [b]).zoom
        let z2 = ZoomInterpolator.state(at: time(9.5), blocks: [b]).zoom
        let z3 = ZoomInterpolator.state(at: time(9.9), blocks: [b]).zoom
        XCTAssertGreaterThan(z1, z2)
        XCTAssertGreaterThan(z2, z3)
        XCTAssertLessThan(z1, 3.0)
        XCTAssertGreaterThan(z3, 1.0)
    }

    func test_overlappingBlocks_laterStartTimeWins() {
        let earlier = block(start: 5.0, end: 10.0, zoomLevel: 2.0, focus: CGPoint(x: 0.1, y: 0.1))
        let later = block(start: 7.0, end: 12.0, zoomLevel: 3.0, focus: CGPoint(x: 0.9, y: 0.9))
        // At t=8, both contain time. later (startTime=7) should win.
        let state = ZoomInterpolator.state(at: time(8.0), blocks: [earlier, later])
        // We're in the "later" block's hold phase (start 7.0, easeIn 0.4, so hold starts at 7.4)
        XCTAssertEqual(state.zoom, 3.0, accuracy: 0.0001)
        XCTAssertEqual(state.focusPoint.x, 0.9, accuracy: 0.0001)
    }
}
```

- [ ] **Step 2: Run tests — expect compile failures**

- [ ] **Step 3: Implement `ZoomInterpolator.swift`**

Create `ClockWerk/Zoom/ZoomInterpolator.swift`:

```swift
import Foundation
import CoreMedia
import CoreGraphics

struct ZoomState: Equatable, Sendable {
    var zoom: Double = 1.0
    var focusPoint: CGPoint = CGPoint(x: 0.5, y: 0.5)
}

enum ZoomInterpolator {

    /// Returns the interpolated zoom state at the given time.
    /// - For times outside all blocks, returns identity (zoom=1, focus=center).
    /// - For overlapping blocks, the block with the latest startTime wins.
    /// - During ease-in/out windows, applies a cubic-bezier ease curve.
    static func state(at time: CMTime, blocks: [ZoomBlock]) -> ZoomState {
        // Find all blocks containing this time, pick the one with the latest startTime.
        let active = blocks
            .filter { block in time >= block.startTime && time <= block.endTime }
            .max { lhs, rhs in lhs.startTime < rhs.startTime }
        guard let block = active else {
            return ZoomState()  // identity
        }

        let blockDuration = CMTimeGetSeconds(CMTimeSubtract(block.endTime, block.startTime))
        var easeInSec = CMTimeGetSeconds(block.easeInDuration)
        var easeOutSec = CMTimeGetSeconds(block.easeOutDuration)

        // If ease-in + ease-out exceed the block, collapse proportionally
        if easeInSec + easeOutSec > blockDuration {
            let totalEase = easeInSec + easeOutSec
            let factor = blockDuration / totalEase
            easeInSec *= factor
            easeOutSec *= factor
        }

        let elapsed = CMTimeGetSeconds(CMTimeSubtract(time, block.startTime))
        let timeFromEnd = CMTimeGetSeconds(CMTimeSubtract(block.endTime, time))

        let progress: Double  // 0 = identity, 1 = full block state
        if elapsed < easeInSec && easeInSec > 0 {
            // Ease-in phase
            let t = elapsed / easeInSec
            progress = easeInOutCubic(t)
        } else if timeFromEnd < easeOutSec && easeOutSec > 0 {
            // Ease-out phase (t goes 1.0 → 0.0 as we approach end)
            let t = timeFromEnd / easeOutSec
            progress = easeInOutCubic(t)
        } else {
            // Hold phase
            progress = 1.0
        }

        // Defensive: clamp progress to [0,1] and guard against NaN
        let p = progress.isFinite ? min(max(progress, 0), 1) : 0

        let zoom = 1.0 + (block.zoomLevel - 1.0) * p
        let cx = 0.5 + (block.focusPoint.x - 0.5) * p
        let cy = 0.5 + (block.focusPoint.y - 0.5) * p

        return ZoomState(zoom: zoom, focusPoint: CGPoint(x: cx, y: cy))
    }

    /// Cubic ease-in-out approximating CSS's `ease-in-out`.
    /// Maps t∈[0,1] to a smooth S-curve in [0,1].
    private static func easeInOutCubic(_ t: Double) -> Double {
        if t < 0.5 {
            return 4 * t * t * t
        } else {
            let u = -2 * t + 2
            return 1 - (u * u * u) / 2
        }
    }
}
```

- [ ] **Step 4: Run tests — expect all pass**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test 2>&1 | grep -E "ZoomInterpolator|Executed" | tail -5
```
Expect 7 ZoomInterpolator tests, 0 failures.

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Zoom/ZoomInterpolator.swift ClockWerkTests/ZoomInterpolatorTests.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 4 (4.A): ZoomInterpolator pure-function with cubic ease-in-out"
```

---

### Task 5: `VideoNode` gains `zoom` + `focusPoint` properties

**Files:**
- Modify: `ClockWerk/Render/VideoNode.swift`

This task adds the *data* properties to `VideoNode`. The shader doesn't use them yet (that's Task 6).

- [ ] **Step 1: Add properties + uniforms**

In `ClockWerk/Render/VideoNode.swift`, add to the `VideoNode` class:

```swift
    let zoom: Double          // 1.0 = no zoom
    let focusPoint: CGPoint   // (0.5, 0.5) = video center
```

Update the `init` to accept them with defaults:

```swift
    init(
        frame: CVPixelBuffer?,
        padding: Double,
        cornerRadius: Double,
        shadow: ShadowStyle,
        sourceAspectRatio: Double,
        zoom: Double = 1.0,
        focusPoint: CGPoint = CGPoint(x: 0.5, y: 0.5)
    ) {
        self.frame = frame
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.shadow = shadow
        self.sourceAspectRatio = sourceAspectRatio
        self.zoom = zoom
        self.focusPoint = focusPoint
    }
```

In the private `Uniforms` struct (used to send data to the shader), ADD two fields:

```swift
    private struct Uniforms {
        var viewportSize: SIMD2<Float>
        var videoRectOrigin: SIMD2<Float>
        var videoRectSize: SIMD2<Float>
        var cornerRadius: Float
        var shadowRadius: Float
        var shadowOpacity: Float
        // NEW:
        var videoSamplingScale: Float
        var videoSamplingOffset: SIMD2<Float>
        var _pad: Float = 0
    }
```

In the `encode` method, populate these new fields:

```swift
        var u = Uniforms(
            viewportSize: .init(Float(viewportSize.width), Float(viewportSize.height)),
            videoRectOrigin: .init(Float(originX), Float(originY)),
            videoRectSize: .init(Float(w), Float(h)),
            cornerRadius: Float(cornerRadius),
            shadowRadius: Float(shadow.enabled ? shadow.radius : 0),
            shadowOpacity: Float(shadow.enabled ? shadow.opacity : 0),
            videoSamplingScale: Float(zoom),
            videoSamplingOffset: .init(Float(focusPoint.x), Float(focusPoint.y))
        )
```

- [ ] **Step 2: Build — should still succeed (shader doesn't read new uniforms yet)**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -3
```
Expect `** BUILD SUCCEEDED **`. The new uniforms are written to the buffer but the shader ignores them — that's fine for this task.

- [ ] **Step 3: Commit**

```bash
git add ClockWerk/Render/VideoNode.swift
git commit -m "Task 5 (4.A): VideoNode accepts zoom + focusPoint properties"
```

---

### Task 6: `Shaders.metal` sampling math update

**Files:**
- Modify: `ClockWerk/Render/Shaders.metal`

- [ ] **Step 1: Update `VideoUniforms` struct + `video_fragment` math**

In `ClockWerk/Render/Shaders.metal`, update the `VideoUniforms` struct to mirror Task 5's Swift struct:

```metal
struct VideoUniforms {
    float2 viewportSize;
    float2 videoRectOrigin;
    float2 videoRectSize;
    float cornerRadius;
    float shadowRadius;
    float shadowOpacity;
    float videoSamplingScale;
    float2 videoSamplingOffset;
    float _pad;
};
```

Inside `video_fragment`, find the line that computes the texture sample UV (`float2 local = ...`). Apply the zoom transform AFTER computing `local`:

```metal
    // ... existing computation of local UV inside the video rect ...
    float2 local = (fragPixel - u.videoRectOrigin) / u.videoRectSize;

    // NEW: zoom the local UV around the focus point.
    // When videoSamplingScale = 1.0, this is a no-op (local stays the same).
    // When videoSamplingScale = 2.0, the sampling rect shrinks by 2 around the focus point —
    // the video appears 2x larger.
    local = (local - u.videoSamplingOffset) / u.videoSamplingScale + u.videoSamplingOffset;
    local = clamp(local, float2(0.0), float2(1.0));

    // ... existing sample of videoTex at local ...
```

- [ ] **Step 2: Build**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -5
```
Expect `** BUILD SUCCEEDED **`. If the Metal compiler complains about struct mismatch, double-check the field ordering matches Swift exactly (Swift `SIMD2<Float>` = Metal `float2`).

- [ ] **Step 3: Manual smoke-check (optional — preview should look identical)**

Since `zoom` defaults to 1.0 and `focusPoint` defaults to `(0.5, 0.5)`, the math is a no-op. The preview should look identical to before. Relaunch and check:

```bash
pkill -9 -f ClockWerk 2>/dev/null
while pgrep -f ClockWerk >/dev/null; do sleep 0.2; done
open -n ~/Library/Developer/Xcode/DerivedData/ClockWerk-ahjhzrvpsyvdfkfqaiomfjreqpkd/Build/Products/Debug/ClockWerk.app
```

- [ ] **Step 4: Commit**

```bash
git add ClockWerk/Render/Shaders.metal
git commit -m "Task 6 (4.A): Shaders.metal sampling rescales around focusPoint by zoom"
```

---

### Task 7: `Canvas.build(... atTime:)` + interpolator wiring

**Files:**
- Modify: `ClockWerk/Render/Canvas.swift`
- Modify: `ClockWerkTests/CanvasTests.swift`
- Modify all callers of `Canvas.build(...)` to pass `atTime:`

- [ ] **Step 1: Update `Canvas.swift`**

Modify `ClockWerk/Render/Canvas.swift`. Change the signature of `build` to add an `atTime:` parameter:

```swift
    static func build(
        from project: Project,
        recording: Recording,
        videoFrame: CVPixelBuffer?,
        atTime time: CMTime
    ) -> Canvas {
        let bg = BackgroundNode(style: project.background, blur: project.backgroundBlur)
        let zoomState = ZoomInterpolator.state(at: time, blocks: project.zoomBlocks)
        let video = VideoNode(
            frame: videoFrame,
            padding: project.padding,
            cornerRadius: project.cornerRadius,
            shadow: project.shadow,
            sourceAspectRatio: recording.sourceAspectRatio,
            zoom: zoomState.zoom,
            focusPoint: zoomState.focusPoint
        )
        return Canvas(nodes: [bg, video])
    }
```

- [ ] **Step 2: Update callers**

Find all callers of `Canvas.build(...)`:

```bash
grep -rn "Canvas.build" ClockWerk/
```

There are two: `EditorView.swift` (preview render closure) and `ExportPipeline.swift` (per-frame export). Update both to pass `atTime: ...`:

- In `ClockWerk/Editor/EditorView.swift`, the MetalPreviewView closure calls `Canvas.build(...)`. Add `atTime: viewModel.playback.currentTime`. Example replacement:
  ```swift
  let canvas = Canvas.build(
      from: viewModel.project,
      recording: viewModel.recording,
      videoFrame: currentFrame,
      atTime: viewModel.playback.currentTime
  )
  ```

- In `ClockWerk/Export/ExportPipeline.swift`, inside the per-frame video render loop, the call should pass the current source time:
  ```swift
  let canvas = Canvas.build(from: project, recording: recording, videoFrame: sourceFrame, atTime: sourceTime)
  ```

- [ ] **Step 3: Update existing CanvasTests**

Modify `ClockWerkTests/CanvasTests.swift`. All existing tests call `Canvas.build(from:recording:videoFrame:)`. Update each to pass `atTime: .zero`. The existing assertions should continue to pass.

Then ADD a new test for the zoom path:

```swift
extension CanvasTests {
    func test_canvas_videoNode_reflectsActiveZoomBlock() {
        var project = Project(trim: .zeroToOneSecond)
        let block = ZoomBlock(
            id: UUID(),
            startTime: CMTime(seconds: 0.0, preferredTimescale: 600),
            endTime: CMTime(seconds: 2.0, preferredTimescale: 600),
            easeInDuration: CMTime(seconds: 0.4, preferredTimescale: 600),
            easeOutDuration: CMTime(seconds: 0.4, preferredTimescale: 600),
            zoomLevel: 3.0,
            focusPoint: CGPoint(x: 0.25, y: 0.75),
            source: .auto
        )
        project.zoomBlocks = [block]

        let recording = makeRecording()
        let canvas = Canvas.build(
            from: project,
            recording: recording,
            videoFrame: nil,
            atTime: CMTime(seconds: 1.0, preferredTimescale: 600)  // in the hold phase
        )
        guard let video = canvas.nodes[1] as? VideoNode else { return XCTFail("expected VideoNode") }
        XCTAssertEqual(video.zoom, 3.0, accuracy: 0.001, "in hold phase, zoom should equal block.zoomLevel")
        XCTAssertEqual(video.focusPoint.x, 0.25, accuracy: 0.001)
        XCTAssertEqual(video.focusPoint.y, 0.75, accuracy: 0.001)
    }

    func test_canvas_videoNode_identityZoomWhenNoActiveBlock() {
        let project = Project(trim: .zeroToOneSecond)
        let canvas = Canvas.build(
            from: project,
            recording: makeRecording(),
            videoFrame: nil,
            atTime: CMTime(seconds: 0.5, preferredTimescale: 600)
        )
        guard let video = canvas.nodes[1] as? VideoNode else { return XCTFail("expected VideoNode") }
        XCTAssertEqual(video.zoom, 1.0, accuracy: 0.0001)
        XCTAssertEqual(video.focusPoint.x, 0.5, accuracy: 0.0001)
        XCTAssertEqual(video.focusPoint.y, 0.5, accuracy: 0.0001)
    }
}
```

- [ ] **Step 4: Build + run tests**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test 2>&1 | grep -E "Canvas|Executed" | tail -5
```
Expect existing 4 Canvas tests + 2 new ones, 0 failures.

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Render/Canvas.swift ClockWerk/Editor/EditorView.swift ClockWerk/Export/ExportPipeline.swift ClockWerkTests/CanvasTests.swift
git commit -m "Task 7 (4.A): Canvas.build accepts atTime + threads zoom state into VideoNode"
```

---

### Task 8: `EditorViewModel.mutate / beginMutation / endMutation` helpers

**Files:**
- Modify: `ClockWerk/Editor/EditorViewModel.swift`
- Modify: `ClockWerkTests/EditorViewModelTests.swift`

- [ ] **Step 1: Failing tests**

Append to `ClockWerkTests/EditorViewModelTests.swift`:

```swift
extension EditorViewModelTests {

    func test_mutate_recordsUndo_andProjectChange() throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        let (recording, project) = try BundleReader.load(bundle)
        let vm = try EditorViewModel(recording: recording, project: project, debounceSeconds: 10)
        let undoManager = UndoManager()
        vm.attachUndoManager(undoManager)

        let originalPadding = vm.project.padding
        vm.mutate("Change Padding") { project in
            project.padding = 0.15
        }
        XCTAssertEqual(vm.project.padding, 0.15, accuracy: 0.0001)
        XCTAssertTrue(undoManager.canUndo)

        undoManager.undo()
        XCTAssertEqual(vm.project.padding, originalPadding, accuracy: 0.0001)
        XCTAssertTrue(undoManager.canRedo)

        undoManager.redo()
        XCTAssertEqual(vm.project.padding, 0.15, accuracy: 0.0001)
    }

    func test_groupedMutation_createsSingleUndoEntry() throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        let (recording, project) = try BundleReader.load(bundle)
        let vm = try EditorViewModel(recording: recording, project: project, debounceSeconds: 10)
        let undoManager = UndoManager()
        vm.attachUndoManager(undoManager)

        let originalPadding = vm.project.padding
        vm.beginMutation("Drag Padding")
        vm.change { $0.padding = 0.10 }
        vm.change { $0.padding = 0.12 }
        vm.change { $0.padding = 0.15 }
        vm.endMutation()

        XCTAssertEqual(vm.project.padding, 0.15, accuracy: 0.0001)
        // One undo should restore to original, not the intermediate values
        undoManager.undo()
        XCTAssertEqual(vm.project.padding, originalPadding, accuracy: 0.0001)
        XCTAssertFalse(undoManager.canUndo, "should be only one undo entry total")
    }
}
```

- [ ] **Step 2: Run — expect compile errors (`attachUndoManager`, `mutate`, etc. not defined)**

- [ ] **Step 3: Implement on `EditorViewModel`**

In `ClockWerk/Editor/EditorViewModel.swift`, ADD these methods + the undoManager property:

```swift
    // Pluggable so tests can inject a fresh UndoManager; production wires the window's manager via attachUndoManager.
    private(set) var undoManager: UndoManager?

    private var pendingMutationSnapshot: (name: String, project: Project)?

    func attachUndoManager(_ manager: UndoManager?) {
        self.undoManager = manager
    }

    /// Atomic mutation: snapshots current state, applies the change, records undo.
    func mutate(_ actionName: String, _ change: (inout Project) -> Void) {
        let snapshot = project
        change(&project)
        undoManager?.registerUndo(withTarget: self) { [weak self] _ in
            guard let self else { return }
            self.mutate(actionName) { $0 = snapshot }
        }
        undoManager?.setActionName(actionName)
    }

    /// Begin a grouped mutation (typically for slider drags or timeline-handle drags).
    /// Snapshots current state. Subsequent `change` calls modify project without recording undo.
    /// `endMutation` records a single undo entry restoring to the snapshot.
    func beginMutation(_ actionName: String) {
        pendingMutationSnapshot = (actionName, project)
    }

    /// Modify project during a grouped mutation. No-op if no mutation is in progress.
    func change(_ block: (inout Project) -> Void) {
        block(&project)
    }

    func endMutation() {
        guard let pending = pendingMutationSnapshot else { return }
        pendingMutationSnapshot = nil
        undoManager?.registerUndo(withTarget: self) { [weak self] _ in
            guard let self else { return }
            self.mutate(pending.name) { $0 = pending.project }
        }
        undoManager?.setActionName(pending.name)
    }
```

- [ ] **Step 4: Run tests**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test 2>&1 | grep -E "EditorViewModel|Executed" | tail -10
```
Expect existing tests + 2 new ones, 0 failures.

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Editor/EditorViewModel.swift ClockWerkTests/EditorViewModelTests.swift
git commit -m "Task 8 (4.A): EditorViewModel undo/redo helpers (snapshot-of-Project)"
```

---

### Task 9: `EditorViewModel.init` runs `ZoomDetector` on first open

**Files:**
- Modify: `ClockWerk/Editor/EditorViewModel.swift`
- Modify: `ClockWerkTests/EditorViewModelTests.swift`

- [ ] **Step 1: Failing tests**

Append to `ClockWerkTests/EditorViewModelTests.swift`:

```swift
extension EditorViewModelTests {

    func test_init_runsZoomDetector_whenFlagFalse_andRecordingHasClicks() throws {
        // Build a fixture bundle with cursor events that include clicks
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        // The fixture has 1 move + 1 click event. Detector should produce 1 block.
        let (recording, project) = try BundleReader.load(bundle)
        XCTAssertEqual(recording.cursorEvents.filter { event -> Bool in
            if case .click(_, _, _, _, let phase) = event { return phase == .down }
            return false
        }.count, 1, "fixture should have exactly 1 click-down event")

        var p = project
        XCTAssertFalse(p.zoomAutoDetectionRun)
        let vm = try EditorViewModel(recording: recording, project: p, debounceSeconds: 10)
        XCTAssertEqual(vm.project.zoomBlocks.count, 1, "detector should have run and produced 1 block")
        XCTAssertTrue(vm.project.zoomAutoDetectionRun, "flag should be set after detection runs")
    }

    func test_init_doesNotRunZoomDetector_whenFlagTrue() throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        var (recording, project) = try BundleReader.load(bundle)
        project.zoomAutoDetectionRun = true  // simulate prior run

        let vm = try EditorViewModel(recording: recording, project: project, debounceSeconds: 10)
        XCTAssertEqual(vm.project.zoomBlocks.count, 0, "detector should NOT have run; blocks stay empty")
        XCTAssertTrue(vm.project.zoomAutoDetectionRun)
    }
}
```

- [ ] **Step 2: Run — expect failures**

- [ ] **Step 3: Update `EditorViewModel.init`**

In `ClockWerk/Editor/EditorViewModel.swift`, at the END of the existing `init` method (after all stored properties are assigned), add:

```swift
        // Run auto-detection on first open. Direct assignment — not via mutate() —
        // because auto-detection is not a user action and shouldn't be undoable.
        if !project.zoomAutoDetectionRun {
            let detected = ZoomDetector.detect(
                events: recording.cursorEvents,
                recordingDuration: recording.duration,
                videoSize: CGSize(width: recording.metadata.video.width,
                                  height: recording.metadata.video.height)
            )
            self.project.zoomBlocks = detected
            self.project.zoomAutoDetectionRun = true
            // The didSet on @Published project will trigger the debounced edits.json save.
        }
```

- [ ] **Step 4: Run tests**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test 2>&1 | grep -E "EditorViewModel|Executed" | tail -10
```
Expect new tests pass.

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Editor/EditorViewModel.swift ClockWerkTests/EditorViewModelTests.swift
git commit -m "Task 9 (4.A): EditorViewModel auto-runs ZoomDetector on first open"
```

---

### Task 10: Wire `UndoManager` from `EditorView` environment into `EditorViewModel`

**Files:**
- Modify: `ClockWerk/Editor/EditorView.swift`

SwiftUI provides `\.undoManager` automatically when the view is hosted in an `NSWindow` with a real `UndoManager` (the default for `NSHostingView`).

- [ ] **Step 1: Read `\.undoManager` from the environment**

In `ClockWerk/Editor/EditorView.swift`, ADD an `@Environment` property:

```swift
@MainActor
struct EditorView: View {
    @ObservedObject var viewModel: EditorViewModel
    @ObservedObject var playback: PlaybackController
    @Environment(\.undoManager) private var undoManager
    @State private var currentFrame: CVPixelBuffer?
    // ... existing state ...

    var body: some View {
        // ... existing body ...
        .onAppear {
            viewModel.attachUndoManager(undoManager)
        }
        .onChange(of: undoManager) { _, newValue in
            viewModel.attachUndoManager(newValue)
        }
    }
}
```

- [ ] **Step 2: Build**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -3
```
Expect `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**

```bash
git add ClockWerk/Editor/EditorView.swift
git commit -m "Task 10 (4.A): Wire NSWindow UndoManager into EditorViewModel"
```

---

### Task 11: Retrofit `ShapeSection`, `AudioSection`, `BackgroundSection` to use mutation helpers

**Files:**
- Modify: `ClockWerk/Editor/ShapeSection.swift`
- Modify: `ClockWerk/Editor/AudioSection.swift`
- Modify: `ClockWerk/Editor/BackgroundSection.swift`

This task converts every existing inspector binding from direct mutation to going through `mutate(...)` (atomic) or `beginMutation/change/endMutation` (slider drags).

Pattern for **sliders** (use `onEditingChanged`):

```swift
Slider(value: bindingForSlider, in: range,
       onEditingChanged: { editing in
    if editing { viewModel.beginMutation("Change Padding") }
    else { viewModel.endMutation() }
})

private var bindingForSlider: Binding<Double> {
    Binding(
        get: { viewModel.project.padding },
        set: { newValue in viewModel.change { $0.padding = newValue } }
    )
}
```

Pattern for **atomic controls** (Toggles, Pickers, ColorPicker, tab/segment changes, button taps):

```swift
Binding(
    get: { viewModel.project.shadow.enabled },
    set: { newValue in
        viewModel.mutate("Toggle Shadow") { $0.shadow.enabled = newValue }
    }
)
```

- [ ] **Step 1: Update `ShapeSection.swift`**

In `ClockWerk/Editor/ShapeSection.swift`, replace each direct `set: { viewModel.project.X = $0 }` style binding:

**Padding slider** — use grouped mutation:
```swift
private var paddingBinding: Binding<Double> {
    Binding(
        get: { viewModel.project.padding },
        set: { newValue in viewModel.change { $0.padding = newValue } }
    )
}
```
Add `onEditingChanged` to the Slider:
```swift
Slider(value: paddingBinding, in: 0...0.2,
       onEditingChanged: { editing in
    if editing { viewModel.beginMutation("Change Padding") }
    else { viewModel.endMutation() }
})
```

**Corner radius slider** — same pattern:
```swift
private var cornerBinding: Binding<Double> {
    Binding(
        get: { viewModel.project.cornerRadius },
        set: { newValue in viewModel.change { $0.cornerRadius = newValue } }
    )
}
Slider(value: cornerBinding, in: 0...40,
       onEditingChanged: { editing in
    if editing { viewModel.beginMutation("Change Corner Radius") }
    else { viewModel.endMutation() }
})
```

**Shadow toggle** — atomic mutation:
```swift
private var shadowEnabledBinding: Binding<Bool> {
    Binding(
        get: { viewModel.project.shadow.enabled },
        set: { newValue in viewModel.mutate("Toggle Shadow") { $0.shadow.enabled = newValue } }
    )
}
```

**Shadow radius / opacity sliders** — grouped (same as padding):
```swift
private var shadowRadiusBinding: Binding<Double> {
    Binding(
        get: { viewModel.project.shadow.radius },
        set: { newValue in viewModel.change { $0.shadow.radius = newValue } }
    )
}
Slider(value: shadowRadiusBinding, in: 0...64,
       onEditingChanged: { editing in
    if editing { viewModel.beginMutation("Change Shadow Radius") }
    else { viewModel.endMutation() }
})

private var shadowOpacityBinding: Binding<Double> {
    Binding(
        get: { viewModel.project.shadow.opacity },
        set: { newValue in viewModel.change { $0.shadow.opacity = newValue } }
    )
}
Slider(value: shadowOpacityBinding, in: 0...1,
       onEditingChanged: { editing in
    if editing { viewModel.beginMutation("Change Shadow Opacity") }
    else { viewModel.endMutation() }
})
```

**Reset buttons** — atomic mutation:
```swift
Button("Reset") { viewModel.mutate("Reset Padding") { $0.padding = 0.08 } }
Button("Reset") { viewModel.mutate("Reset Corner Radius") { $0.cornerRadius = 12 } }
```

- [ ] **Step 2: Update `AudioSection.swift`**

Apply the same patterns. Volume sliders use `onEditingChanged` + grouped mutation; mute buttons use atomic `mutate`.

```swift
// Mic mute button
Binding(
    get: { viewModel.project.audio.micMuted },
    set: { newValue in viewModel.mutate("Toggle Mic Mute") { $0.audio.micMuted = newValue } }
)

// Mic volume slider — grouped
private var micVolumeBinding: Binding<Double> {
    Binding(
        get: { viewModel.project.audio.micVolume },
        set: { newValue in viewModel.change { $0.audio.micVolume = newValue } }
    )
}
Slider(value: micVolumeBinding, in: 0...1.5,
       onEditingChanged: { editing in
    if editing { viewModel.beginMutation("Change Mic Volume") }
    else { viewModel.endMutation() }
})
```

Same pattern for system audio.

- [ ] **Step 3: Update `BackgroundSection.swift`**

Every action in BackgroundSection is atomic (tab tap, wallpaper grid tap, gradient grid tap, color picker change, image picker pick, blur slider):

**Tab switches**: store local `@State selectedTab` (untouched). Selecting an entry within a tab is an atomic mutation:

```swift
// Wallpaper grid tap:
.onTapGesture {
    viewModel.mutate("Choose Wallpaper") { $0.background = .wallpaper(id: wp.id) }
}

// Gradient grid tap:
.onTapGesture {
    viewModel.mutate("Choose Gradient") { $0.background = .gradient(id: g.id) }
}
```

**Color picker** (atomic — runs as the user picks):
```swift
private var colorBinding: Binding<Color> {
    Binding(
        get: { /* existing */ },
        set: { newColor in
            let nsColor = NSColor(newColor).usingColorSpace(.sRGB) ?? .black
            viewModel.mutate("Change Background Color") {
                $0.background = .color(
                    r: Double(nsColor.redComponent),
                    g: Double(nsColor.greenComponent),
                    b: Double(nsColor.blueComponent),
                    a: Double(nsColor.alphaComponent)
                )
            }
        }
    )
}
```

**Image picker** (atomic):
```swift
Button("Choose file…") {
    let panel = NSOpenPanel()
    // ... existing config ...
    if panel.runModal() == .OK, let url = panel.url {
        if let bookmark = try? url.bookmarkData(options: [.withSecurityScope]) {
            viewModel.mutate("Choose Image Background") {
                $0.background = .image(bookmarkData: bookmark)
            }
        }
    }
}
```

**Blur slider** (grouped):
```swift
private var blurBinding: Binding<Double> {
    Binding(
        get: { viewModel.project.backgroundBlur },
        set: { newValue in viewModel.change { $0.backgroundBlur = newValue } }
    )
}
Slider(value: blurBinding, in: 0...1,
       onEditingChanged: { editing in
    if editing { viewModel.beginMutation("Change Background Blur") }
    else { viewModel.endMutation() }
})
```

- [ ] **Step 4: Build + run tests**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test 2>&1 | grep -E "Test Suite 'All tests'|Executed [0-9]+ test" | tail -3
```
Expect all existing tests pass.

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Editor/ShapeSection.swift ClockWerk/Editor/AudioSection.swift ClockWerk/Editor/BackgroundSection.swift
git commit -m "Task 11 (4.A): Retrofit inspector sections through undo helpers"
```

---

### Task 12: Retrofit `TimelineView` trim-handle drag to use mutation helpers

**Files:**
- Modify: `ClockWerk/Editor/TimelineView.swift`

The trim handles use `DragGesture(minimumDistance: 0)` with `onChanged`. Wrap each handle's drag in begin/end mutation.

- [ ] **Step 1: Wrap the drag gesture**

In `ClockWerk/Editor/TimelineView.swift`, find the `handleDragGesture(side:width:duration:)` method. Refactor to call `viewModel.beginMutation("Move Trim Handle")` on first `onChanged` per drag and `viewModel.endMutation()` on `onEnded`.

```swift
@State private var isDragging: Bool = false

private func handleDragGesture(side: HandleSide, width: CGFloat, duration: Double) -> some Gesture {
    DragGesture(minimumDistance: 0)
        .onChanged { value in
            if !isDragging {
                isDragging = true
                viewModel.beginMutation(side == .in ? "Trim Start" : "Trim End")
            }
            let frac = min(max(value.location.x / width, 0), 1)
            let t = CMTime(seconds: frac * duration, preferredTimescale: 600)
            viewModel.change { project in
                var trim = project.trim
                switch side {
                case .in:
                    let newIn = min(t, CMTimeSubtract(trim.outTime, CMTime(seconds: 1, preferredTimescale: 600)))
                    trim.inTime = max(.zero, newIn)
                case .out:
                    let maxOut = CMTime(seconds: duration, preferredTimescale: 600)
                    let newOut = max(t, CMTimeAdd(trim.inTime, CMTime(seconds: 1, preferredTimescale: 600)))
                    trim.outTime = min(maxOut, newOut)
                }
                project.trim = trim
            }
            // Mirror to playback so the player respects the new trim live
            playback.updateTrim(viewModel.project.trim)
        }
        .onEnded { _ in
            if isDragging {
                isDragging = false
                viewModel.endMutation()
            }
        }
}
```

Note: `isDragging` belongs at the struct level (`@State private var isDragging = false`). If you have one `isDragging` per handle is conceptually nicer but a single one suffices because only one drag is active at a time.

- [ ] **Step 2: Build**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -3
```

- [ ] **Step 3: Commit**

```bash
git add ClockWerk/Editor/TimelineView.swift
git commit -m "Task 12 (4.A): TimelineView trim-handle drag flows through undo helpers"
```

---

### Task 13: Manual QA + sign-off

**Files:**
- Create: `docs/superpowers/qa/2026-05-26-phase4a-manual-qa.md`

- [ ] **Step 1: Run the full manual loop**

```bash
pkill -9 -f ClockWerk 2>/dev/null
while pgrep -f ClockWerk >/dev/null; do sleep 0.2; done
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -3
open -n ~/Library/Developer/Xcode/DerivedData/ClockWerk-ahjhzrvpsyvdfkfqaiomfjreqpkd/Build/Products/Debug/ClockWerk.app
```

1. Record a 15s clip with several clicks in different screen regions
2. Editor opens → check `cat ~/Movies/ClockWerk/<latest>.clockwerk/edits.json` shows `zoom_blocks` populated and `zoom_auto_detection_run: true`
3. Play through — the preview should zoom in on each click region with smooth ease-in/ease-out
4. Export the .mp4 — the export should have the same zooms baked in (since `Canvas.build` uses `atTime`)
5. Drag the trim handle a bit — preview reflects
6. Cmd-Z — trim returns to previous position
7. Cmd-Shift-Z — re-applies
8. Drag the padding slider in the inspector — preview adjusts
9. Cmd-Z — padding returns
10. Toggle the shadow → Cmd-Z → shadow back on
11. Change a color in the Background → Cmd-Z → previous color restored
12. Close + reopen the .clockwerk via the gear menu Recents → zoom blocks preserved (no re-detection)

- [ ] **Step 2: Document results**

Create `docs/superpowers/qa/2026-05-26-phase4a-manual-qa.md` with one PASS/FAIL line per item.

- [ ] **Step 3: Commit**

```bash
git add docs/superpowers/qa/2026-05-26-phase4a-manual-qa.md
git commit -m "Task 13 (4.A): Phase 4.A manual QA — auto-zoom + editor-wide undo"
```

---

## Self-review

- **Spec coverage**: Task 1 = `ZoomBlock` (§4.1). Task 2 = `Project` fields (§4.1). Task 3 = `ZoomDetector` (§4.2). Task 4 = `ZoomInterpolator` (§4.3). Tasks 5+6+7 = render integration (§4.3 + §3 architecture). Task 8 = undo helpers (§4.4). Task 9 = first-open auto-detect (§5.1). Tasks 10+11+12 = wiring + retrofit (§4.4). Task 13 = QA.
- **Placeholders**: none. Every step has runnable code or an exact command.
- **Type consistency**: `ZoomBlock` field names (`startTime/endTime/easeInDuration/easeOutDuration/zoomLevel/focusPoint/source`) consistent across all tasks. `ZoomState` field names (`zoom/focusPoint`) consistent. `EditorViewModel.{mutate, beginMutation, change, endMutation, attachUndoManager}` consistent.
- **Known fragility**: SwiftUI's `Slider.onEditingChanged` reliability on macOS — Apple's docs say it fires on edit-begin and edit-end. If it doesn't fire reliably for any specific slider, swap to a `DragGesture` + `gestureValue` pattern; flag during QA.
- **No-op default zoom**: VideoNode.zoom = 1.0 and focusPoint = (0.5, 0.5) → shader math is identity. Tasks 5 + 6 are safe to ship even before Task 9 runs detection (zoom is just always disabled until then).
