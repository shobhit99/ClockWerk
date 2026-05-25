# ClockWerk Phase 4 — Zoom System

**Status:** Draft — pending user review
**Date:** 2026-05-26
**Author:** shobhit99 (with claude)
**Phase:** 4 of 10 — adds Screen Studio's headline feature: automatic zoom on click events plus manual zoom blocks, with smooth bezier easing and undo/redo across the editor.

---

## 1. Context

Phase 1 captured cursor click events into `cursor.jsonl` (already shipping). Phase 2 built the editor + Metal scene-graph compositor + MP4 export. The `cursor.jsonl` data has been sitting unused; Phase 4 finally puts it to work.

The zoom system gives every recording a Screen Studio-style "auto-zoom on what the user clicks" effect: viewers see the action focused. Manual zoom blocks let the user override or supplement the auto-detected ones. The whole system rides on the existing Metal compositor with one shader tweak.

This phase also lands a cross-cutting feature: **Undo/Redo for the entire editor**, not just zoom. Every Project mutation becomes undoable via Cmd-Z / Cmd-Shift-Z.

### Roadmap context

| Phase | Deliverable | Status |
|---|---|---|
| 1 | Capture MVP | ✅ Done |
| 2 | Editor (trim + style + preview + MP4 export) | ✅ Done (2.A–2.D) |
| 3 | Cursor rendering from cursor.jsonl | Future (defer or skip — auto-zoom uses the same data) |
| **4** | **Zoom system** | **This document** |
| 5 | Webcam overlay | Future |
| 6 | Audio processing | Future |
| 7 | Captions + transcription | Future |
| 8 | Text annotations + masking | Future |
| 9 | Presets, polish, licensing | Future |
| 10 | iOS capture + device frames | Future |

---

## 2. Phase 4 scope (locked-in decisions)

| Decision | Choice | Notes |
|---|---|---|
| Block creation modes | **Auto + Manual** | Auto runs once on first editor open. Manual via inspector button. |
| Auto-detection heuristic | **Smart**: per-click, plus de-noising — if a click is within 1.5s of the previous block's end AND within 80px of its focus point, extend the previous block instead of creating a new one. | Configurable via internal `ZoomDetector.Options`. |
| Zoom level | **Fixed default (2.0×) per block, adjustable via inspector slider** | Range 1.0–4.0 in UI; init/setter clamps internally to [1.0, 8.0]. |
| Manual block creation | **"Add Zoom at playhead" button in inspector** | Creates a 1.5s block at the current playhead, 2.0×, focused at video center. Free-form rectangle-on-canvas comes in Phase 9. |
| Timeline placement | **Second stacked track below the trim track** | Always visible. Reuses the existing TimelineView. |
| Inspector | **Always-visible "Zoom" section** alongside Background/Shape/Audio | When no block is selected, shows a list of all blocks + Add button. When selected, shows controls for that block. |
| Rendering approach | **Zoom is a property of `VideoNode`** (not a separate RenderNode) | One shader uniform change; no new pipeline state. |
| Animation | **Cubic bezier ease-in (~0.4s) + hold + ease-out (~0.6s)** | Hard-coded curve; configurable per-block in Phase 9. |
| Persistence | **`Project.zoomBlocks: [ZoomBlock]` + `Project.zoomAutoDetectionRun: Bool`** | Same `edits.json` debounced save as everything else. |
| Auto-detection re-run | **Sticky flag** — runs once, then never. Deletion is permanent. | "Regenerate" UI in Phase 9. |
| Undo/Redo | **Editor-wide, via `UndoManager`** — covers all Project mutations, not just zoom | Snapshot-of-Project approach; one undo entry per gesture via `beginMutation/endMutation`. |
| Focus point editing | **Read-only in v1** — user sees where the zoom is centered but can't move it | Click-drag editing the focus point comes in Phase 9. |

### Explicit non-goals for Phase 4

- Capture-time "instant zoom" detection (during recording) — defer
- Manual zoom via free-form rectangle on canvas — defer to Phase 9 polish
- Editing focus point (click-drag the zoom center) — defer to Phase 9
- Motion blur on zoom transitions
- Aspect-ratio-aware reframing for vertical exports (we're 16:9 only)
- Configurable easing curve per block
- Maximum zoom level enforcement based on resolution (pixelation warning)
- Disable-all-auto-zooms global toggle (just delete them in v1)
- Snap-to-grid or snap-to-no-overlap on drag
- "Regenerate auto-zooms" button
- Per-operation undo (we use snapshot-of-Project; suffices for v1)

---

## 3. Architecture

```
┌──────────────────────────────────────────────────────────────────────────────┐
│ Editor (existing, extended)                                                   │
│                                                                                │
│  ┌──────────────────────────────────────┐  ┌─────────────────────────────┐    │
│  │ Canvas preview (Metal)               │  │ Inspector                   │    │
│  │  Background → VideoNode(zoom,        │  │  Background                 │    │
│  │  focusPoint) per frame               │  │  Shape                      │    │
│  └──────────────────────────────────────┘  │  Zoom        ← NEW          │    │
│                                              │  Audio                      │    │
│  ┌──────────────────────────────────────┐  └─────────────────────────────┘    │
│  │ Transport row (existing)              │                                     │
│  └──────────────────────────────────────┘                                     │
│                                                                                │
│  ┌──────────────────────────────────────────────────────────────────────┐    │
│  │ Timeline                                                              │    │
│  │  ┌────────────────────────────────────────────────────────────────┐  │    │
│  │  │ Trim track (existing)                                           │  │    │
│  │  └────────────────────────────────────────────────────────────────┘  │    │
│  │  ┌────────────────────────────────────────────────────────────────┐  │    │
│  │  │ Zoom track  ← NEW                                              │  │    │
│  │  │  ▢▢ ░░░░ ▢▢ ░░ ▢▢      (draggable pills)                       │  │    │
│  │  └────────────────────────────────────────────────────────────────┘  │    │
│  └──────────────────────────────────────────────────────────────────────┘    │
└──────────────────────────────────────────────────────────────────────────────┘
```

### Data flow at render (60Hz)

```
EditorView body re-renders (playback.currentTime ticks)
 → Canvas.build(project, recording, videoFrame: currentFrame, atTime: currentTime)
    ↓
    ZoomInterpolator.state(at: currentTime, blocks: project.zoomBlocks)
    → returns ZoomState { zoom: Double, focusPoint: CGPoint }
    ↓
    VideoNode(frame:, padding:, cornerRadius:, shadow:,
              sourceAspectRatio:, zoom: state.zoom, focusPoint: state.focusPoint)
    ↓
 → Compositor.render(canvas, time:, into: drawable)
    → BackgroundNode encodes (unchanged — background does not zoom)
    → VideoNode encodes with zoom + focusPoint uniforms
       (fragment shader rescales the local sampling UV)
```

### Detector lifecycle (one-shot)

```
EditorViewModel.init:
  if !project.zoomAutoDetectionRun {
      let detected = ZoomDetector.detect(
          events: recording.cursorEvents,
          recordingDuration: recording.duration,
          videoSize: CGSize(recording.metadata.video.width, .height)
      )
      project.zoomBlocks = detected
      project.zoomAutoDetectionRun = true
      // didSet on @Published project → debounced edits.json save
  }
```

### Three architectural principles

1. **Zoom is data, not a node.** `Project.zoomBlocks` is the source of truth. `VideoNode` just receives the interpolated transform per frame. No new render node, no new Metal pipeline, no new render pass.
2. **Pure-function interpolation.** `ZoomInterpolator.state(at:blocks:)` is stateless; given `(time, blocks)` it returns `ZoomState`. Easy to unit-test, no surprises during scrub or play.
3. **Editor-wide undo, not zoom-specific.** Every Project mutation flows through `EditorViewModel.mutate(...)` which snapshots the prior state into the `UndoManager`. Zoom operations inherit undo for free; existing controls (trim handles, sliders) get retrofitted to the same path.

---

## 4. Components

### 4.1 Storage / data

- **`ZoomBlock.swift`** (new) — `Codable, Equatable, Sendable, Identifiable` value type:
  ```swift
  struct ZoomBlock: Codable, Equatable, Sendable, Identifiable {
      let id: UUID
      var startTime: CMTime
      var endTime: CMTime
      var easeInDuration: CMTime
      var easeOutDuration: CMTime
      var zoomLevel: Double         // 1.0…8.0
      var focusPoint: CGPoint       // normalized 0…1 in video texture coords
      var source: Source

      enum Source: String, Codable, Sendable { case auto, manual }
  }
  ```
  Initializer clamps `zoomLevel` to `[1.0, 8.0]`, `focusPoint.x/y` to `[0, 1]`, durations to ≥ 0. JSON keys snake_case (`start_seconds`, `end_seconds`, etc.).

- **`Project.swift`** (modify) — add:
  ```swift
  var zoomBlocks: [ZoomBlock] = []
  var zoomAutoDetectionRun: Bool = false
  ```
  Both `decodeIfPresent` with defaults so older `edits.json` files round-trip cleanly. JSON keys: `zoom_blocks`, `zoom_auto_detection_run`.

### 4.2 Detection

- **`ZoomDetector.swift`** (new) — pure value-type logic:
  ```swift
  enum ZoomDetector {
      struct Options: Sendable {
          var preLead: Double          // 0.2s — block starts before the click
          var postHold: Double         // 2.0s — block ends after the click
          var easeIn: Double           // 0.4s
          var easeOut: Double          // 0.6s
          var dedupWindow: Double      // 1.5s — within this from prev block end, dedupe
          var dedupPixelRadius: Double // 80px — within this from prev focus, dedupe
          var minBlockDuration: Double // 0.5s
          var defaultZoomLevel: Double // 2.0

          static let `default` = Options(...)
      }

      static func detect(
          events: [CursorEvent],
          recordingDuration: CMTime,
          videoSize: CGSize,
          options: Options = .default
      ) -> [ZoomBlock]
  }
  ```
  Algorithm:
  1. Filter to `.click(_, _, _, _, phase: .down)` events.
  2. Walk chronologically. For each click:
     - If a prior block exists AND `(clickTime - prevBlock.endTime) < dedupWindow` AND `pixelDistance(focusPoint, prevBlock.focusPoint) < dedupPixelRadius`: extend `prevBlock.endTime = clickTime + postHold`.
     - Else: create a new block with `startTime = clickTime - preLead`, `endTime = clickTime + postHold`, `zoomLevel = defaultZoomLevel`, `focusPoint = (click.x / videoSize.width, click.y / videoSize.height)`, `source = .auto`.
  3. Clamp all `endTime ≤ recordingDuration`. Clamp `startTime ≥ .zero`.
  4. Filter out blocks shorter than `minBlockDuration`.

### 4.3 Render layer

- **`ZoomInterpolator.swift`** (new) — pure function:
  ```swift
  struct ZoomState: Equatable, Sendable {
      var zoom: Double = 1.0
      var focusPoint: CGPoint = CGPoint(x: 0.5, y: 0.5)
  }

  enum ZoomInterpolator {
      static func state(at time: CMTime, blocks: [ZoomBlock]) -> ZoomState
  }
  ```
  Walks `blocks`, finds the one containing `time` (with "later startTime wins" for overlaps). If none → returns identity (`zoom=1.0, focusPoint=(0.5,0.5)`). Inside a block:
  - During ease-in: linearly interpolate `t = (time - start) / easeIn`, evaluate cubic bezier `(0.4, 0.0, 0.2, 1.0)` (Apple's "easeInOut" knockoff) to get the eased fraction, lerp zoom from 1.0 to block.zoomLevel and focusPoint from center to block.focusPoint.
  - During hold: full zoom on block's focus point.
  - During ease-out: reverse of ease-in.
  - Outside block: identity.
  
  If `easeIn + easeOut > endTime - startTime`, collapse proportionally so the curves still fit.

- **`VideoNode.swift`** (modify) — add two new properties:
  ```swift
  let zoom: Double          // default 1.0
  let focusPoint: CGPoint   // default (0.5, 0.5)
  ```
  Pass as `videoSamplingScale: Float` and `videoSamplingOffset: SIMD2<Float>` in the existing `VideoUniforms` struct.

- **`Shaders.metal`** (modify) — `video_fragment`'s local-UV math becomes:
  ```metal
  // Original: local = (fragPixel - u.videoRectOrigin) / u.videoRectSize
  // New: zoom the local UV around the focus point
  float2 local = (fragPixel - u.videoRectOrigin) / u.videoRectSize;
  local = (local - u.videoSamplingOffset) / u.videoSamplingScale + u.videoSamplingOffset;
  ```
  One-line change. When `videoSamplingScale = 1.0`, the result equals the original (no zoom). When `videoSamplingScale = 2.0`, the sampling rect shrinks by 2 around the focus point — the video appears 2× larger.

- **`Canvas.swift`** (modify) — signature:
  ```swift
  static func build(from project: Project, recording: Recording, videoFrame: CVPixelBuffer?, atTime time: CMTime) -> Canvas
  ```
  Inside: calls `ZoomInterpolator.state(at: time, blocks: project.zoomBlocks)`, threads the result into `VideoNode`. All existing callers update to pass `time`.

### 4.4 Undo/Redo

- **`EditorViewModel.swift`** (modify) — adds the mutation helpers:
  ```swift
  // For single, atomic mutations (e.g., Delete, Add, Background tab change).
  func mutate(_ actionName: String, _ change: (inout Project) -> Void) {
      let snapshot = project
      change(&project)
      undoManager?.registerUndo(withTarget: self) { [weak self] _ in
          guard let self else { return }
          self.mutate(actionName) { $0 = snapshot }
      }
      undoManager?.setActionName(actionName)
  }

  // For grouped mutations (e.g., slider drag, timeline handle drag).
  private var pendingMutationSnapshot: (name: String, project: Project)?

  func beginMutation(_ actionName: String) {
      pendingMutationSnapshot = (actionName, project)
  }

  func change(_ block: (inout Project) -> Void) {
      block(&project)
  }

  func endMutation() {
      guard let p = pendingMutationSnapshot else { return }
      pendingMutationSnapshot = nil
      undoManager?.registerUndo(withTarget: self) { [weak self] _ in
          guard let self else { return }
          self.mutate(p.name) { $0 = p.project }
      }
      undoManager?.setActionName(p.name)
  }
  ```
  `undoManager` is the editor `NSWindow`'s manager, propagated via SwiftUI's `Environment(\.undoManager)`.

- All existing inspector controls **retrofit** to call `mutate(...)` (atomic) or `beginMutation/change/endMutation` (grouped). Bindings replaced with custom Bindings that call these methods.

### 4.5 EditorViewModel — zoom-specific methods

```swift
@Published var selectedZoomBlockID: UUID?

func addZoomBlock(atPlayhead time: CMTime) {
    mutate("Add Zoom") { project in
        let id = UUID()
        let block = ZoomBlock(
            id: id,
            startTime: max(.zero, time - .preLead),
            endTime: min(self.recording.duration, time + .manualHold),
            ...
            source: .manual
        )
        project.zoomBlocks.append(block)
    }
    selectedZoomBlockID = newlyAddedId  // (snapshot+restore the id separately if needed)
}

func deleteZoomBlock(_ id: UUID) {
    mutate("Delete Zoom") { project in
        project.zoomBlocks.removeAll { $0.id == id }
    }
    if selectedZoomBlockID == id { selectedZoomBlockID = nil }
}

func updateZoomBlock(_ block: ZoomBlock) {
    mutate("Edit Zoom") { project in
        if let idx = project.zoomBlocks.firstIndex(where: { $0.id == block.id }) {
            project.zoomBlocks[idx] = block
        }
    }
}
```

In `init`: if `!project.zoomAutoDetectionRun`, run detection, assign blocks (directly, NOT via `mutate` — auto-detection isn't a user action), flip the flag.

### 4.6 UI — Timeline

- **`TimelineView.swift`** (modify) — restructure into two rows:
  - Existing trim track on top (unchanged content).
  - `ZoomTrackRow(viewModel:)` below.

- **`ZoomTrackRow.swift`** (new) — for each `ZoomBlock`, renders a draggable pill. Click selects (writes `selectedZoomBlockID`). Drag body moves; drag edges resize. `Delete` key removes when selected. Renders the playhead as a vertical line spanning both rows.

### 4.7 UI — Inspector

- **`ZoomSection.swift`** (new) — always-visible section between `ShapeSection` and `AudioSection`. Two states based on `viewModel.selectedZoomBlockID`:
  - **No selection**: "Zoom" header, "Add Zoom at playhead" button, then a list of all blocks (one row per block: time range + zoom level + delete icon). Clicking a row selects it.
  - **Selected**: header showing time range, zoom-level slider (1.0–4.0), small focus-point preview (read-only thumbnail with a dot), Delete + Deselect buttons.

- **`InspectorView.swift`** (modify) — insert `ZoomSection(viewModel:)` between `ShapeSection` and `AudioSection`.

### 4.8 Files at a glance

```
ClockWerk/Storage/ZoomBlock.swift              NEW
ClockWerk/Storage/Project.swift                MODIFY (zoomBlocks + flag)
ClockWerk/Zoom/ZoomDetector.swift              NEW
ClockWerk/Zoom/ZoomInterpolator.swift          NEW
ClockWerk/Render/Canvas.swift                  MODIFY (atTime parameter)
ClockWerk/Render/VideoNode.swift               MODIFY (zoom + focusPoint)
ClockWerk/Render/Shaders.metal                 MODIFY (sampling math)
ClockWerk/Editor/EditorViewModel.swift         MODIFY (undo helpers + zoom methods)
ClockWerk/Editor/TimelineView.swift            MODIFY (split into two rows)
ClockWerk/Editor/ZoomTrackRow.swift            NEW
ClockWerk/Editor/InspectorView.swift           MODIFY (insert ZoomSection)
ClockWerk/Editor/ZoomSection.swift             NEW
(existing inspector controls: ShapeSection, BackgroundSection, AudioSection — MODIFY
 to retrofit Bindings through the new mutate/beginMutation paths for undo support)
```

12 files touched, 5 new. The new `Zoom/` directory keeps detection + interpolation logic colocated and testable.

---

## 5. Data flow

### 5.1 Editor open (with auto-detection)

```
AppCoordinator.stopRequested → BundleReader.load → (Recording, Project)
  - older Project: zoomBlocks = [], zoomAutoDetectionRun = false
EditorWindowController.init → EditorViewModel.init:
  if !project.zoomAutoDetectionRun {
      project.zoomBlocks = ZoomDetector.detect(events: recording.cursorEvents,
                                                recordingDuration: recording.duration,
                                                videoSize: ...)
      project.zoomAutoDetectionRun = true
      // @Published change triggers debounced edits.json save (1s)
  }
```

### 5.2 Render frame

```
60Hz CADisplayLink → preview render closure → Canvas.build(... atTime: currentTime)
  → ZoomInterpolator.state(at: currentTime, blocks: project.zoomBlocks) → ZoomState
  → VideoNode(zoom: state.zoom, focusPoint: state.focusPoint, …)
  → Compositor.render → MetalLayer.drawable
```

### 5.3 Manual block creation

```
User clicks "Add Zoom at playhead" in ZoomSection
 → viewModel.addZoomBlock(atPlayhead: playback.currentTime)
 → mutate("Add Zoom") { project in append new block with source: .manual }
 → selectedZoomBlockID = block.id
 → @Published fires → ZoomSection re-renders with the new block selected
                  → ZoomTrackRow re-renders with the new pill
 → Debounced edits.json save 1s later
 → Undo entry "Add Zoom" registered with UndoManager (Cmd-Z removes the block)
```

### 5.4 Drag block on timeline

```
User press-down on a pill → ZoomTrackRow.beginMutation("Move Zoom")
User drags → ZoomTrackRow.change { project in update block.startTime / .endTime }
User release → ZoomTrackRow.endMutation
 → One undo entry "Move Zoom" registered (snapshot from press-down)
 → Debounced save 1s later
```

### 5.5 Slider change in inspector

```
User press-down on zoom-level slider → ZoomSection.beginMutation("Change Zoom Level")
User drags → ZoomSection.change { project in selected block.zoomLevel = newValue }
User release → ZoomSection.endMutation
 → One undo entry registered
 → Preview re-renders in real time (already since the @Published fires per change)
 → Debounced save 1s later
```

### 5.6 Delete

```
User selects block, presses Delete (or clicks trash in inspector)
 → viewModel.deleteZoomBlock(id)
 → mutate("Delete Zoom") { project in zoomBlocks.removeAll { $0.id == id } }
 → selectedZoomBlockID = nil
 → @Published → UI removes pill, switches inspector to no-selection view
 → Undo entry "Delete Zoom" (Cmd-Z restores the block at the same position)
```

### 5.7 Overlapping blocks

`ZoomInterpolator` resolves at render time:
- Find all blocks where `block.startTime ≤ time ≤ block.endTime`.
- Pick the one with the latest `startTime`. Tie-broken by latest `id` (UUIDs include a creation timestamp's randomness).
- Return that block's state.

No edit-time de-duplication. Users see the result and can fix by dragging or deleting.

### 5.8 Persistence

Same `EditsWriter`-based debounced save as everything else in Phase 2.C. `Project`'s `didSet` triggers the 1-second-debounce save. Window close calls `viewModel.saveImmediately()`.

### 5.9 Auto-detection re-run prevention

`zoomAutoDetectionRun = true` after the first detection. On subsequent opens of the same bundle, `init` checks the flag and skips re-running. User deletions are sticky. No "regenerate" UI in v1.

---

## 6. Error handling

### 6.1 Error classes

| Class | Examples | Strategy |
|---|---|---|
| **No clicks** | Recording without Accessibility permission → empty cursor.jsonl | `ZoomDetector` returns `[]`. Editor opens with empty zoom track. |
| **Block past recording end** | Detector adds postHold beyond duration | Clamped in `ZoomDetector` (endTime ≤ recordingDuration). |
| **Focus point out of bounds** | Click coord outside recording resolution (rare) | Clamp to [0,1] in `ZoomBlock.init`. |
| **Block too short** | Dedupe leaves a 0.3s block | Filtered out via `minBlockDuration` in detector. |
| **Bezier at boundaries** | `time == startTime` | Easing function clamps `t ∈ [0,1]` before evaluation; outside the block returns identity. |
| **Overlapping blocks** | User drags one block onto another | "Later startTime wins"; UI shows them visually overlapping (no error). |
| **Zoom level out of sensible range** | Internal mis-set | UI slider clamped to [1, 4]; `ZoomBlock.init` clamps to [1, 8]. |
| **`zoomAutoDetectionRun` true but user wants fresh** | No UI for this in v1 | User adds blocks manually instead. Phase 9 adds "Regenerate". |
| **Render NaN** | Defensive: `ZoomInterpolator` returns identity if it ever produces NaN | Shader receives sane uniforms; one bad frame at most. |
| **Save fails** | Disk full / permission revoked | Existing `EditorViewModel` save-failure banner. |

### 6.2 Detection fails soft

If `ZoomDetector` throws or produces garbage for any reason, the editor opens with an empty zoom track and recording works normally. We never block editor open on detection. Detection runs synchronously after the view loads (it's pure-function and fast — sub-millisecond for typical recordings).

### 6.3 Logging

New `os.Logger` category: `zoom`. Events:

- `zoom: detector ran. <N> events → <M> blocks (kept <X>, deduped <Y>, filtered short <Z>)` — once per first-open detection
- `zoom: blocks at render time = <count>, active at t=<seconds>s = <id>` — debug only
- `zoom: focus point clamped from (x,y) to (cx,cy)` — when out-of-bounds input is corrected
- `zoom: save failed: <error>` — reuses existing save-failure path

### 6.4 What we deliberately don't handle in v1

- Concurrent edits to the same Project from multiple windows (we only open one)
- Snap behaviors on drag (snap-to-no-overlap, snap-to-grid)
- "Useful block" warnings (e.g., block shorter than ease-in + ease-out)
- Per-operation undo history (snapshot of entire Project is good enough)

---

## 7. Testing

### 7.1 Layer 1 — Unit tests

- `ZoomBlockTests`: Codable round-trip, init clamping, forward-compat with older JSON
- `ZoomDetectorTests`: empty → [], single click → one block, dedup window + radius behavior, focus-point math, block-end clamping, min-duration filter, all blocks marked `.auto`, Options threading
- `ZoomInterpolatorTests`: identity outside any block, monotonic ease-in/out, full zoom during hold, block boundaries, overlapping blocks pick later startTime, NaN-defensive returns identity
- `ProjectTests` (extend): new fields round-trip, backward compat
- `EditorViewModelTests` (extend): add/delete/move zoom block, auto-detection on first open, sticky flag, **undo of add** restores empty list, **redo** re-creates same block (same UUID), grouped mutation creates one undo entry

Coverage target: 80%+ on `ZoomDetector`, `ZoomInterpolator`, new `EditorViewModel` methods, `ZoomBlock` Codable.

### 7.2 Layer 2 — Scene-graph construction tests

`CanvasTests` (extend):
- `Canvas.build(... atTime:)` with no blocks → VideoNode.zoom = 1.0, focusPoint = (0.5, 0.5)
- With a block active at time → VideoNode reflects interpolated state
- During ease-in window → VideoNode.zoom is between 1.0 and block.zoomLevel
- During ease-out window → VideoNode.zoom decreasing toward 1.0

### 7.3 Layer 3 — Render-output integration

`CompositorIntegrationTests` (extend): render a fully-zoomed canvas (zoom = 2.0, focusPoint = (0.5, 0.5)) on a deterministic synthetic frame; read back pixels; assert the sampling math is correct (canvas-center pixel === source-center pixel; canvas-quarter pixel === source-3/8 pixel).

### 7.4 Layer 4 — Manual QA

- Record 15s clip with clicks in 3+ regions
- Editor opens → zoom blocks auto-appear
- Play through → zooms anticipate clicks, ease in/out smoothly
- Drag block → timing shifts
- Resize block → duration changes
- Slide zoom level slider → magnification updates
- Delete block → no zoom at that point
- "Add Zoom" button → manual block appears at playhead
- **Cmd-Z multiple times** — undo through a sequence of mixed edits (add, drag, slider, delete)
- **Cmd-Shift-Z** redoes
- Close + reopen → blocks preserved
- Export MP4 → zoom baked in, matches preview

### 7.5 What we don't test

- Perceptual quality of bezier easing (subjective)
- Performance benchmarks for `ZoomInterpolator` (O(n) per frame, trivially fast)
- Memory cost of snapshot-based undo (each snapshot ~1KB; 100-step history = 100KB; fine)

### 7.6 Test seams

No new protocols. Detector and interpolator are pure functions; view model is `@MainActor` and directly testable.

---

## 8. Risks and open questions

### 8.1 Known risks

| Risk | Likelihood | Impact | Mitigation |
|---|---|---|---|
| Bezier easing feels "too jumpy" or "too slow" by default | Medium | Low | Easy to tweak the bezier control points; iterate during manual QA |
| `Project` snapshot for undo grows large with many zoom blocks | Low | Low | Even 100 blocks ≈ 30KB; fine for typical recordings |
| Existing inspector controls retrofit to undo path introduces subtle bugs | Medium | Medium | Test each control after retrofit; the snapshot approach is hard to get wrong because it's "save and restore everything" |
| Auto-detection picks bad clusters for users with click-heavy UIs (e.g., text editors) | Medium | Low | Dedup heuristic mitigates; users can delete unwanted blocks; "Regenerate" UI in Phase 9 |
| Focus point read-only feels limiting to users who want to nudge | Medium | Low | Phase 9 adds drag-to-edit; auto-detection picks good points in most cases |

### 8.2 Open questions (resolvable during implementation)

- Exact bezier control points (start with Apple's easeInOut, iterate during QA)
- Default values for detector Options (preLead, postHold, dedupWindow) — sensible starting values listed but may need tuning
- Should the manual "Add Zoom" block be 1.5s long, 2.0s, 1.0s? Pick 1.5s as a starting default; adjust if QA flags it
- Undo grouping for slider drags currently uses gesture begin/end. Does SwiftUI's Slider fire those reliably? Test during implementation

---

## 9. Out of scope (explicit reminders)

Anything below is **not** part of Phase 4:

- Capture-time "instant zoom" auto-detection
- Manual zoom via drag-rectangle on the canvas
- Click-drag editing of focus point
- Motion blur on zoom transitions
- Aspect-ratio reframing for vertical exports
- Configurable bezier curves per block
- "Regenerate auto-zooms" button
- Snap-to-no-overlap or snap-to-grid on drag
- Per-operation undo (we use snapshot-of-Project)
- Pixelation warning at high zoom levels
- Disable-all-auto-zooms global toggle

---

## 10. Sub-plan split

Phase 4 is decomposed into three sub-plans, each shippable:

- **4.A — Auto-zoom rendering + Undo/Redo foundation**: `ZoomBlock` + `Project` fields + `ZoomDetector` + `ZoomInterpolator` + `Canvas` + `VideoNode` + `Shaders.metal` + `EditorViewModel.mutate/beginMutation/endMutation` + retrofit existing inspector controls. After this lands, auto-detected zooms render correctly during playback and Cmd-Z undoes any edit. No new editor UI for zoom blocks yet. ~12 tasks.
- **4.B — Zoom timeline track + selection + inspector**: `ZoomTrackRow`, restructured `TimelineView`, `ZoomSection` + `InspectorView` insertion, selection state, drag/resize/delete interactions, zoom-level slider. ~9 tasks.
- **4.C — Manual zoom**: "Add Zoom at playhead" button on `ZoomSection`, plus the actual `addZoomBlock(atPlayhead:)` method on `EditorViewModel`. Mostly UI wiring since 4.B already provides selection + editing for existing blocks. ~3 tasks.
