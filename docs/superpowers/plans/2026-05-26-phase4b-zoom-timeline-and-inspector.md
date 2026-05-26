# Phase 4.B — Zoom Timeline Track + Inspector Section Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a second timeline track that shows zoom blocks as draggable rectangles, plus a "Zoom" section in the inspector that edits the selected block, all wired through the existing `EditorViewModel` undo helpers from 4.A.

**Architecture:** Selection state lives in `EditorViewModel` as a new `@Published var selectedZoomBlockID: UUID?`. Timeline becomes a `VStack` of (trim row, zoom row). The new `ZoomTrackRow` SwiftUI view renders each block as a colored rectangle, owns its own gestures (tap-to-select, drag-body-to-move, drag-edge-to-resize, Delete-key-removes), and routes mutations through `viewModel.mutate(...)` / `beginMutation` / `change` / `endMutation`. The new `ZoomSection` inspector view binds to `viewModel.selectedZoomBlock` and shows either a list (no selection) or per-block controls (slider for `zoomLevel`, read-only focus point display, source label, Delete button) when a block is selected.

**Tech Stack:** Swift 6 (`@MainActor` strict concurrency), SwiftUI for views/gestures, AppKit `UndoManager` propagated via `Environment(\.undoManager)`, `CMTime` for all time math (timescale 600), XCTest for unit tests, `xcodebuild test` for running. Adds zero new dependencies.

**Conventions to follow (matching 4.A code):**
- Inspector sliders use `onEditingChanged` + `viewModel.beginMutation`/`endMutation` for drag-grouped undo, with a custom `Binding<Double>` whose `set` calls `viewModel.change { ... }`.
- Atomic mutations (toggle, delete, add) use `viewModel.mutate(actionName) { ... }`.
- `CMTime` arithmetic uses `CMTimeAdd`, `CMTimeSubtract`, `CMTimeMaximum`, `CMTimeMinimum`. Timescale is 600 unless reading from another CMTime.
- Tests use `BundleFixtureBuilder.minimalValid(in: tmpDir)` for `(Recording, Project)` pairs. UndoManager attached via `vm.attachUndoManager(undoManager)`.
- Build & test: `xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -derivedDataPath build test -only-testing:ClockWerkTests/<ClassName> GENERATE_INFOPLIST_FILE=YES` (the `GENERATE_INFOPLIST_FILE=YES` is required for the test bundle to codesign).

**Out of scope (deferred to 4.C / Phase 9):**
- "Add Zoom at playhead" button (4.C).
- Click-drag editing of focus point (Phase 9).
- Multi-block selection.
- Snap-to-grid / snap-to-no-overlap.
- Visual indicator of ease-in / ease-out regions inside the zoom rectangle (a single solid rectangle is enough for v1).

---

## File Structure

```
ClockWerk/Editor/EditorViewModel.swift           MODIFY  (selection state + zoom methods)
ClockWerk/Editor/EditorView.swift                MODIFY  (timeline frame height bump)
ClockWerk/Editor/TimelineView.swift              MODIFY  (split into trim row + zoom row)
ClockWerk/Editor/ZoomTrackRow.swift              NEW     (zoom track visual + gestures)
ClockWerk/Editor/InspectorView.swift             MODIFY  (insert ZoomSection)
ClockWerk/Editor/ZoomSection.swift               NEW     (inspector zoom controls)
ClockWerkTests/EditorViewModelTests.swift        MODIFY  (selection + delete + update tests)
```

Two new files, five modified. The two new files keep all the zoom UI logic close together; existing files only get small, targeted insertions.

---

### Task 1: EditorViewModel — selection state

Add `selectedZoomBlockID` and a derived `selectedZoomBlock` accessor. No tests yet — it's pure storage; the next tasks will test the methods that use it.

**Files:**
- Modify: `ClockWerk/Editor/EditorViewModel.swift` (around line 18, just above the `pendingMutationSnapshot` declaration)

- [ ] **Step 1: Add the property and computed getter**

In `ClockWerk/Editor/EditorViewModel.swift`, insert these lines immediately after `private(set) var undoManager: UndoManager?` (around line 17) and before `private var pendingMutationSnapshot: ...`:

```swift
    // MARK: - Selection

    /// ID of the currently-selected zoom block in the timeline. `nil` when no block
    /// is selected (the inspector then shows the all-blocks list view). Editor UI
    /// state only — not persisted to edits.json.
    @Published var selectedZoomBlockID: UUID?

    /// The zoom block currently selected by `selectedZoomBlockID`, or `nil` if no
    /// selection or the ID no longer exists (e.g., after an undo that removed it).
    var selectedZoomBlock: ZoomBlock? {
        guard let id = selectedZoomBlockID else { return nil }
        return project.zoomBlocks.first { $0.id == id }
    }
```

- [ ] **Step 2: Build check**

Run: `xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -derivedDataPath build build 2>&1 | tail -5`

Expected: `** BUILD SUCCEEDED **`. If a compile error names `UUID`, ensure `Foundation` is imported (it already is at the top of the file).

- [ ] **Step 3: Commit**

```bash
git add ClockWerk/Editor/EditorViewModel.swift
git commit -m "EditorViewModel: add selectedZoomBlockID for timeline selection"
```

---

### Task 2: EditorViewModel — deleteZoomBlock

Atomic-mutate delete + clear the selection if it pointed at the deleted block.

**Files:**
- Modify: `ClockWerk/Editor/EditorViewModel.swift` (add method after `endMutation()`)
- Test: `ClockWerkTests/EditorViewModelTests.swift` (append new test cases)

- [ ] **Step 1: Write the failing test**

Append to `ClockWerkTests/EditorViewModelTests.swift` (inside the existing `extension EditorViewModelTests`, after the last test):

```swift
    func test_deleteZoomBlock_removesAndClearsSelection() throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        let (recording, project) = try BundleReader.load(bundle)
        let vm = try EditorViewModel(recording: recording, project: project, debounceSeconds: 10)
        vm.attachUndoManager(UndoManager())

        let block = ZoomBlock(
            id: UUID(),
            startTime: CMTime(seconds: 1, preferredTimescale: 600),
            endTime: CMTime(seconds: 3, preferredTimescale: 600),
            easeInDuration: CMTime(seconds: 0.4, preferredTimescale: 600),
            easeOutDuration: CMTime(seconds: 0.6, preferredTimescale: 600),
            zoomLevel: 2.0,
            focusKeyframes: [FocusKeyframe(time: CMTime(seconds: 1, preferredTimescale: 600), point: CGPoint(x: 0.5, y: 0.5))],
            source: .manual
        )
        vm.project.zoomBlocks = [block]
        vm.selectedZoomBlockID = block.id

        vm.deleteZoomBlock(block.id)

        XCTAssertTrue(vm.project.zoomBlocks.isEmpty)
        XCTAssertNil(vm.selectedZoomBlockID)
    }

    func test_deleteZoomBlock_undoRestoresBlockAndSelection() throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        let (recording, project) = try BundleReader.load(bundle)
        let vm = try EditorViewModel(recording: recording, project: project, debounceSeconds: 10)
        let undoManager = UndoManager()
        vm.attachUndoManager(undoManager)

        let block = ZoomBlock(
            id: UUID(),
            startTime: CMTime(seconds: 1, preferredTimescale: 600),
            endTime: CMTime(seconds: 3, preferredTimescale: 600),
            easeInDuration: CMTime(seconds: 0.4, preferredTimescale: 600),
            easeOutDuration: CMTime(seconds: 0.6, preferredTimescale: 600),
            zoomLevel: 2.5,
            focusKeyframes: [FocusKeyframe(time: CMTime(seconds: 1, preferredTimescale: 600), point: CGPoint(x: 0.5, y: 0.5))],
            source: .manual
        )
        vm.project.zoomBlocks = [block]

        vm.deleteZoomBlock(block.id)
        XCTAssertTrue(vm.project.zoomBlocks.isEmpty)

        undoManager.undo()
        XCTAssertEqual(vm.project.zoomBlocks.count, 1)
        XCTAssertEqual(vm.project.zoomBlocks[0].id, block.id)
        XCTAssertEqual(vm.project.zoomBlocks[0].zoomLevel, 2.5, accuracy: 0.0001)
    }
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -derivedDataPath build test -only-testing:ClockWerkTests/EditorViewModelTests/test_deleteZoomBlock_removesAndClearsSelection GENERATE_INFOPLIST_FILE=YES 2>&1 | tail -10`

Expected: compile error — `Value of type 'EditorViewModel' has no member 'deleteZoomBlock'`.

- [ ] **Step 3: Implement deleteZoomBlock**

In `ClockWerk/Editor/EditorViewModel.swift`, append a new MARK section after the `endMutation()` method (around line 55):

```swift
    // MARK: - Zoom block mutations

    /// Delete a zoom block by ID. Registered as one undo entry ("Delete Zoom").
    /// If the deleted block was selected, the selection is also cleared (and restored
    /// by undo — selectedZoomBlock will resolve again once the block is back).
    func deleteZoomBlock(_ id: UUID) {
        mutate("Delete Zoom") { project in
            project.zoomBlocks.removeAll { $0.id == id }
        }
        if selectedZoomBlockID == id {
            selectedZoomBlockID = nil
        }
    }
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -derivedDataPath build test -only-testing:ClockWerkTests/EditorViewModelTests GENERATE_INFOPLIST_FILE=YES 2>&1 | grep -E "Executed|FAILED|error:" | tail -3`

Expected: `Executed N tests, with 0 failures (...)` where N includes the two new tests.

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Editor/EditorViewModel.swift ClockWerkTests/EditorViewModelTests.swift
git commit -m "EditorViewModel: deleteZoomBlock with undo + selection clear"
```

---

### Task 3: EditorViewModel — updateZoomBlock

Atomic-mutate update for inline edits where there's no obvious begin/end gesture (e.g., toggles or values changed in one shot). Slider drags will use `beginMutation`/`change`/`endMutation` directly — they don't need this helper.

**Files:**
- Modify: `ClockWerk/Editor/EditorViewModel.swift` (add method below `deleteZoomBlock`)
- Test: `ClockWerkTests/EditorViewModelTests.swift` (append new test cases)

- [ ] **Step 1: Write the failing test**

Append to `ClockWerkTests/EditorViewModelTests.swift`:

```swift
    func test_updateZoomBlock_replacesByIDAndRegistersUndo() throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        let (recording, project) = try BundleReader.load(bundle)
        let vm = try EditorViewModel(recording: recording, project: project, debounceSeconds: 10)
        let undoManager = UndoManager()
        vm.attachUndoManager(undoManager)

        let id = UUID()
        let block = ZoomBlock(
            id: id,
            startTime: CMTime(seconds: 1, preferredTimescale: 600),
            endTime: CMTime(seconds: 3, preferredTimescale: 600),
            easeInDuration: CMTime(seconds: 0.4, preferredTimescale: 600),
            easeOutDuration: CMTime(seconds: 0.6, preferredTimescale: 600),
            zoomLevel: 2.0,
            focusKeyframes: [FocusKeyframe(time: CMTime(seconds: 1, preferredTimescale: 600), point: CGPoint(x: 0.5, y: 0.5))],
            source: .manual
        )
        vm.project.zoomBlocks = [block]

        var updated = block
        updated.zoomLevel = 3.5
        vm.updateZoomBlock(updated)

        XCTAssertEqual(vm.project.zoomBlocks[0].zoomLevel, 3.5, accuracy: 0.0001)

        undoManager.undo()
        XCTAssertEqual(vm.project.zoomBlocks[0].zoomLevel, 2.0, accuracy: 0.0001)
    }

    func test_updateZoomBlock_unknownID_isNoOp() throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        let (recording, project) = try BundleReader.load(bundle)
        let vm = try EditorViewModel(recording: recording, project: project, debounceSeconds: 10)
        vm.attachUndoManager(UndoManager())

        let ghost = ZoomBlock(
            id: UUID(),
            startTime: CMTime(seconds: 1, preferredTimescale: 600),
            endTime: CMTime(seconds: 3, preferredTimescale: 600),
            easeInDuration: CMTime(seconds: 0.4, preferredTimescale: 600),
            easeOutDuration: CMTime(seconds: 0.6, preferredTimescale: 600),
            zoomLevel: 2.0,
            focusKeyframes: [FocusKeyframe(time: CMTime(seconds: 1, preferredTimescale: 600), point: CGPoint(x: 0.5, y: 0.5))],
            source: .manual
        )

        let before = vm.project.zoomBlocks
        vm.updateZoomBlock(ghost)
        XCTAssertEqual(vm.project.zoomBlocks, before, "updating an unknown block ID must not mutate the project")
    }
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -derivedDataPath build test -only-testing:ClockWerkTests/EditorViewModelTests/test_updateZoomBlock_replacesByIDAndRegistersUndo GENERATE_INFOPLIST_FILE=YES 2>&1 | tail -10`

Expected: compile error — `Value of type 'EditorViewModel' has no member 'updateZoomBlock'`.

- [ ] **Step 3: Implement updateZoomBlock**

In `ClockWerk/Editor/EditorViewModel.swift`, immediately below the `deleteZoomBlock` method, add:

```swift
    /// Replace a zoom block (matched by ID) with the given updated value. Atomic
    /// undo entry. If no block with that ID exists, this is a no-op (no mutation,
    /// no undo entry). Use `beginMutation`/`change`/`endMutation` for slider/drag
    /// gestures instead — this is for one-shot updates (toggles, picker changes).
    func updateZoomBlock(_ block: ZoomBlock, actionName: String = "Edit Zoom") {
        guard project.zoomBlocks.contains(where: { $0.id == block.id }) else { return }
        mutate(actionName) { project in
            if let idx = project.zoomBlocks.firstIndex(where: { $0.id == block.id }) {
                project.zoomBlocks[idx] = block
            }
        }
    }
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -derivedDataPath build test -only-testing:ClockWerkTests/EditorViewModelTests GENERATE_INFOPLIST_FILE=YES 2>&1 | grep -E "Executed|FAILED|error:" | tail -3`

Expected: `Executed N tests, with 0 failures (...)`.

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Editor/EditorViewModel.swift ClockWerkTests/EditorViewModelTests.swift
git commit -m "EditorViewModel: updateZoomBlock with atomic undo"
```

---

### Task 4: ZoomTrackRow — initial render-only view

Create the new file with no interactions yet — just a row that renders blocks as colored rectangles plus the playhead. Wire it temporarily inside `TimelineView` below the trim track so we can visually verify the layout before adding gestures.

**Files:**
- Create: `ClockWerk/Editor/ZoomTrackRow.swift`
- Modify: `ClockWerk/Editor/TimelineView.swift` (wrap existing body in a VStack with the new row below)
- Modify: `ClockWerk/Editor/EditorView.swift` (bump the timeline frame from 56 to 96 so the new row fits)

- [ ] **Step 1: Create ZoomTrackRow.swift with the render-only view**

Create `ClockWerk/Editor/ZoomTrackRow.swift`:

```swift
import SwiftUI
import CoreMedia

/// Second timeline track that renders the project's zoom blocks as colored
/// rectangles. v1 is read-only here; tap-to-select, drag-to-move, and
/// drag-to-resize get added in subsequent tasks.
@MainActor
struct ZoomTrackRow: View {
    @ObservedObject var viewModel: EditorViewModel
    @ObservedObject var playback: PlaybackController

    /// Visual height of the row. Picked to read clearly next to the 44pt trim
    /// track without dominating it.
    static let height: CGFloat = 32

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let durationSeconds = CMTimeGetSeconds(viewModel.recording.duration)
            let playheadFraction = fractionFor(playback.currentTime, duration: durationSeconds)

            ZStack(alignment: .leading) {
                // Background track
                Capsule()
                    .fill(Color.black.opacity(0.35))
                    .frame(height: Self.height)

                // Zoom blocks
                ForEach(viewModel.project.zoomBlocks) { block in
                    let blockFraction = fractionFor(block.startTime, duration: durationSeconds)
                    let blockWidth = max(0, (fractionFor(block.endTime, duration: durationSeconds) - blockFraction) * width)
                    blockRectangle(for: block)
                        .frame(width: blockWidth, height: Self.height)
                        .offset(x: blockFraction * width)
                }

                // Playhead
                Rectangle()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: 2, height: Self.height + 6)
                    .offset(x: playheadFraction * width)
            }
        }
        .frame(height: Self.height)
    }

    @ViewBuilder
    private func blockRectangle(for block: ZoomBlock) -> some View {
        let isSelected = viewModel.selectedZoomBlockID == block.id
        let fill: Color = block.source == .auto
            ? Color.purple.opacity(isSelected ? 0.85 : 0.55)
            : Color.orange.opacity(isSelected ? 0.85 : 0.55)
        RoundedRectangle(cornerRadius: 4)
            .fill(fill)
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(Color.white.opacity(isSelected ? 0.9 : 0.0), lineWidth: 1.5)
            )
    }

    private func fractionFor(_ time: CMTime, duration: Double) -> CGFloat {
        guard duration > 0 else { return 0 }
        return CGFloat(min(max(CMTimeGetSeconds(time) / duration, 0), 1))
    }
}
```

- [ ] **Step 2: Wrap TimelineView body in a VStack and add ZoomTrackRow below the trim row**

In `ClockWerk/Editor/TimelineView.swift`, replace the entire `body` property (currently lines 12–55) with:

```swift
    var body: some View {
        VStack(spacing: 8) {
            trimRow
            ZoomTrackRow(viewModel: viewModel, playback: playback)
        }
    }

    private var trimRow: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let durationSeconds = CMTimeGetSeconds(viewModel.recording.duration)
            let inFraction  = fractionFor(viewModel.project.trim.inTime, duration: durationSeconds)
            let outFraction = fractionFor(viewModel.project.trim.outTime, duration: durationSeconds)
            let playheadFraction = fractionFor(playback.currentTime, duration: durationSeconds)

            ZStack(alignment: .leading) {
                // Background track — darker than the system default for better contrast
                Capsule()
                    .fill(Color.black.opacity(0.55))
                    .frame(height: 44)

                // Highlighted (kept) range
                Rectangle()
                    .fill(Color.accentColor.opacity(0.30))
                    .frame(width: max(0, (outFraction - inFraction) * width), height: 44)
                    .offset(x: inFraction * width)

                // Playhead
                Rectangle()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: 2, height: 50)
                    .offset(x: playheadFraction * width)

                // In handle
                handleView()
                    .offset(x: inFraction * width - 6)
                    .gesture(handleDragGesture(side: .in, width: width, duration: durationSeconds))

                // Out handle
                handleView()
                    .offset(x: outFraction * width - 6)
                    .gesture(handleDragGesture(side: .out, width: width, duration: durationSeconds))
            }
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { location in
                let frac = min(max(location.x / width, 0), 1)
                let t = CMTime(seconds: frac * durationSeconds, preferredTimescale: 600)
                playback.seek(to: t)
            }
        }
        .frame(height: 56)
    }
```

(The rest of `TimelineView` — `handleView`, `handleDragGesture`, `fractionFor` — stays unchanged.)

- [ ] **Step 3: Bump the timeline frame in EditorView**

In `ClockWerk/Editor/EditorView.swift`, change line 60:

```swift
                TimelineView(viewModel: viewModel, playback: viewModel.playback)
                    .frame(height: 56)
```

to:

```swift
                TimelineView(viewModel: viewModel, playback: viewModel.playback)
                    .frame(height: 96)
```

- [ ] **Step 4: Build & verify visually**

Run: `pkill -f ClockWerk; xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -derivedDataPath build build 2>&1 | tail -3 && open build/Build/Products/Debug/ClockWerk.app`

Expected: `** BUILD SUCCEEDED **`. App launches. Open a previously-recorded bundle. You should now see two stacked tracks at the bottom — the existing trim handles on top, and below it a darker capsule with one or more purple rectangles (auto-detected zoom blocks) and a playhead line through both rows.

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Editor/ZoomTrackRow.swift ClockWerk/Editor/TimelineView.swift ClockWerk/Editor/EditorView.swift
git commit -m "Timeline: add render-only ZoomTrackRow below trim track"
```

---

### Task 5: ZoomTrackRow — tap-to-select

Tapping a block rectangle sets `viewModel.selectedZoomBlockID = block.id`. Tapping the background (no block hit) clears the selection.

**Files:**
- Modify: `ClockWerk/Editor/ZoomTrackRow.swift`

- [ ] **Step 1: Add the selection gestures**

In `ClockWerk/Editor/ZoomTrackRow.swift`, replace the entire `body` property with this version (adds a `.contentShape(Rectangle())` + background tap, and an `.onTapGesture` per block):

```swift
    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let durationSeconds = CMTimeGetSeconds(viewModel.recording.duration)
            let playheadFraction = fractionFor(playback.currentTime, duration: durationSeconds)

            ZStack(alignment: .leading) {
                // Background track
                Capsule()
                    .fill(Color.black.opacity(0.35))
                    .frame(height: Self.height)

                // Zoom blocks — tap to select
                ForEach(viewModel.project.zoomBlocks) { block in
                    let blockFraction = fractionFor(block.startTime, duration: durationSeconds)
                    let blockWidth = max(0, (fractionFor(block.endTime, duration: durationSeconds) - blockFraction) * width)
                    blockRectangle(for: block)
                        .frame(width: blockWidth, height: Self.height)
                        .offset(x: blockFraction * width)
                        .onTapGesture {
                            viewModel.selectedZoomBlockID = block.id
                        }
                }

                // Playhead
                Rectangle()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: 2, height: Self.height + 6)
                    .offset(x: playheadFraction * width)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                // Tap on bare track background deselects. SwiftUI delivers this only
                // when no inner .onTapGesture above consumed the event.
                viewModel.selectedZoomBlockID = nil
            }
        }
        .frame(height: Self.height)
    }
```

- [ ] **Step 2: Build & verify**

Run: `pkill -f ClockWerk; xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -derivedDataPath build build 2>&1 | tail -3 && open build/Build/Products/Debug/ClockWerk.app`

Expected: `** BUILD SUCCEEDED **`. Tapping a purple block makes it appear with a white outline. Tapping the empty area of the zoom row clears the outline.

- [ ] **Step 3: Commit**

```bash
git add ClockWerk/Editor/ZoomTrackRow.swift
git commit -m "ZoomTrackRow: tap blocks to select, tap background to deselect"
```

---

### Task 6: ZoomTrackRow — drag block body to move

Pressing on a block's body (not the edges) and dragging shifts both `startTime` and `endTime` by the same delta, preserving duration and clamping to `[0, recordingDuration]`.

**Files:**
- Modify: `ClockWerk/Editor/ZoomTrackRow.swift`

- [ ] **Step 1: Add the drag gesture state and gesture**

In `ClockWerk/Editor/ZoomTrackRow.swift`, add a `@State` for drag tracking near the top of the struct (after `static let height: CGFloat = 32`):

```swift
    private enum DragMode {
        case body
        case leftEdge
        case rightEdge
    }

    /// Per-block drag state. `nil` between drags. Captures (a) the block ID being
    /// dragged, (b) whether we're moving the body or resizing an edge, and
    /// (c) the original startTime/endTime so we can compute deltas without
    /// accumulating floating-point drift.
    @State private var activeDrag: (id: UUID, mode: DragMode, originalStart: CMTime, originalEnd: CMTime)?
```

- [ ] **Step 2: Replace the per-block view with a draggable version**

In the same file, inside `body`, replace the `ForEach(viewModel.project.zoomBlocks) { block in ... }` (the one added in Task 5) with this version that wires up a `DragGesture`:

```swift
                ForEach(viewModel.project.zoomBlocks) { block in
                    let blockFraction = fractionFor(block.startTime, duration: durationSeconds)
                    let blockWidth = max(0, (fractionFor(block.endTime, duration: durationSeconds) - blockFraction) * width)
                    blockRectangle(for: block)
                        .frame(width: blockWidth, height: Self.height)
                        .offset(x: blockFraction * width)
                        .onTapGesture {
                            viewModel.selectedZoomBlockID = block.id
                        }
                        .gesture(dragGesture(for: block, width: width, duration: durationSeconds))
                }
```

- [ ] **Step 3: Implement `dragGesture(for:width:duration:)`**

Add this method at the bottom of the `ZoomTrackRow` struct (after `fractionFor`):

```swift
    /// Body-drag moves the block (preserving its duration). Edge resizing comes
    /// in the next task; for now any drag is treated as a body move.
    private func dragGesture(for block: ZoomBlock, width: CGFloat, duration: Double) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .local)
            .onChanged { value in
                if activeDrag == nil {
                    activeDrag = (block.id, .body, block.startTime, block.endTime)
                    viewModel.selectedZoomBlockID = block.id
                    viewModel.beginMutation("Move Zoom")
                }
                guard let drag = activeDrag, drag.id == block.id else { return }
                guard duration > 0, width > 0 else { return }
                let deltaSeconds = Double(value.translation.width) * duration / Double(width)
                applyDrag(drag: drag, deltaSeconds: deltaSeconds, duration: duration)
            }
            .onEnded { _ in
                if activeDrag != nil {
                    activeDrag = nil
                    viewModel.endMutation()
                }
            }
    }

    /// Apply the current drag delta to `viewModel.project.zoomBlocks` for the block
    /// referenced in `drag`. Pure mutation via `viewModel.change { ... }` so the
    /// preview re-renders live and undo coalesces into one entry via the
    /// surrounding beginMutation/endMutation.
    private func applyDrag(
        drag: (id: UUID, mode: DragMode, originalStart: CMTime, originalEnd: CMTime),
        deltaSeconds: Double,
        duration: Double
    ) {
        let timescale: CMTimeScale = 600
        let deltaTime = CMTime(seconds: deltaSeconds, preferredTimescale: timescale)
        let totalDur = CMTime(seconds: duration, preferredTimescale: timescale)
        let minLength = CMTime(seconds: 0.5, preferredTimescale: timescale)

        viewModel.change { project in
            guard let idx = project.zoomBlocks.firstIndex(where: { $0.id == drag.id }) else { return }
            var b = project.zoomBlocks[idx]
            switch drag.mode {
            case .body:
                // Preserve duration; clamp the whole window to [0, totalDur].
                let blockLen = CMTimeSubtract(drag.originalEnd, drag.originalStart)
                var newStart = CMTimeAdd(drag.originalStart, deltaTime)
                if newStart < .zero { newStart = .zero }
                let maxStart = CMTimeSubtract(totalDur, blockLen)
                if newStart > maxStart { newStart = maxStart }
                b.startTime = newStart
                b.endTime = CMTimeAdd(newStart, blockLen)
            case .leftEdge:
                // Resize from the left: clamp so endTime - newStart ≥ minLength
                // and newStart ≥ 0.
                var newStart = CMTimeAdd(drag.originalStart, deltaTime)
                if newStart < .zero { newStart = .zero }
                let maxStart = CMTimeSubtract(drag.originalEnd, minLength)
                if newStart > maxStart { newStart = maxStart }
                b.startTime = newStart
            case .rightEdge:
                // Resize from the right: clamp so newEnd - startTime ≥ minLength
                // and newEnd ≤ totalDur.
                var newEnd = CMTimeAdd(drag.originalEnd, deltaTime)
                if newEnd > totalDur { newEnd = totalDur }
                let minEnd = CMTimeAdd(drag.originalStart, minLength)
                if newEnd < minEnd { newEnd = minEnd }
                b.endTime = newEnd
            }
            project.zoomBlocks[idx] = b
        }
    }
```

- [ ] **Step 4: Build & verify visually**

Run: `pkill -f ClockWerk; xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -derivedDataPath build build 2>&1 | tail -3 && open build/Build/Products/Debug/ClockWerk.app`

Expected: `** BUILD SUCCEEDED **`. Pressing on a zoom block and dragging horizontally moves the block along the timeline. It clamps at 0 and at the recording's end. Cmd-Z undoes the move in one go (one undo entry per drag). Selecting the block while dragging happens automatically (a side-effect of `viewModel.selectedZoomBlockID = block.id` at drag start).

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Editor/ZoomTrackRow.swift
git commit -m "ZoomTrackRow: drag block body to move; one undo entry per drag"
```

---

### Task 7: ZoomTrackRow — drag edges to resize

Pressing within the first 8 pixels of a block (left edge) or last 8 pixels (right edge) starts a resize instead of a move. Implementation: in the `DragGesture` `.onChanged` handler, when `activeDrag == nil`, inspect `value.startLocation.x` relative to the block's drawn bounds. If within edge zones, mode is `.leftEdge` or `.rightEdge`. Otherwise `.body`.

**Files:**
- Modify: `ClockWerk/Editor/ZoomTrackRow.swift`

- [ ] **Step 1: Replace the dragGesture method to detect edge zones**

In `ClockWerk/Editor/ZoomTrackRow.swift`, replace `dragGesture(for:width:duration:)` with this version:

```swift
    /// Determines drag mode (body/leftEdge/rightEdge) from where the press
    /// landed, then forwards the in-progress delta to `applyDrag`.
    private func dragGesture(for block: ZoomBlock, width: CGFloat, duration: Double) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .local)
            .onChanged { value in
                if activeDrag == nil {
                    let mode = dragModeFor(startLocationX: value.startLocation.x,
                                           block: block,
                                           width: width,
                                           duration: duration)
                    activeDrag = (block.id, mode, block.startTime, block.endTime)
                    viewModel.selectedZoomBlockID = block.id
                    let actionName: String
                    switch mode {
                    case .body:      actionName = "Move Zoom"
                    case .leftEdge:  actionName = "Resize Zoom Start"
                    case .rightEdge: actionName = "Resize Zoom End"
                    }
                    viewModel.beginMutation(actionName)
                }
                guard let drag = activeDrag, drag.id == block.id else { return }
                guard duration > 0, width > 0 else { return }
                let deltaSeconds = Double(value.translation.width) * duration / Double(width)
                applyDrag(drag: drag, deltaSeconds: deltaSeconds, duration: duration)
            }
            .onEnded { _ in
                if activeDrag != nil {
                    activeDrag = nil
                    viewModel.endMutation()
                }
            }
    }

    /// Decide which mode based on where the press landed inside the block. The
    /// edge handle is the outer 8pt strip on each side, except when the block
    /// is too narrow (<24pt drawn width) — in that case the whole thing is body
    /// drag, since there's no room for usable edge handles. `localX` is the
    /// DragGesture's startLocation in the block view's local coordinates
    /// (0 at the block's left edge, blockWidth at its right edge).
    private func dragModeFor(
        startLocationX localX: CGFloat,
        block: ZoomBlock,
        width: CGFloat,
        duration: Double
    ) -> DragMode {
        guard duration > 0, width > 0 else { return .body }
        let blockStartFrac = fractionFor(block.startTime, duration: duration)
        let blockEndFrac   = fractionFor(block.endTime,   duration: duration)
        let blockWidth     = (blockEndFrac - blockStartFrac) * width
        guard blockWidth >= 24 else { return .body }
        let edge: CGFloat = 8
        if localX <= edge { return .leftEdge }
        if localX >= blockWidth - edge { return .rightEdge }
        return .body
    }
```

- [ ] **Step 2: Build & verify visually**

Run: `pkill -f ClockWerk; xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -derivedDataPath build build 2>&1 | tail -3 && open build/Build/Products/Debug/ClockWerk.app`

Expected: `** BUILD SUCCEEDED **`. Drag the left edge of a block → only its start time changes (right edge stays put). Drag the right edge → only the end time changes. Drag the middle → the whole block translates. Each drag is one undo entry; the action name in Edit menu reflects which (Move/Resize Start/Resize End).

- [ ] **Step 3: Commit**

```bash
git add ClockWerk/Editor/ZoomTrackRow.swift
git commit -m "ZoomTrackRow: drag block edges to resize start/end; minimum 0.5s block"
```

---

### Task 8: ZoomSection — inspector view (list + per-block controls)

Create the new file in one shot. Two states bound to `viewModel.selectedZoomBlock`: a list of all blocks when nothing is selected (each row shows time range + level + a trash icon, plus a disabled "Add Zoom at playhead" stub that 4.C will wire up), and a per-block edit panel when a block is selected (zoom-level slider 1.0–8.0, read-only focus-point display, source label, Delete button, "Done" to deselect). The level slider routes through `beginMutation` / `change` / `endMutation` so an entire drag becomes one undo.

**Files:**
- Create: `ClockWerk/Editor/ZoomSection.swift`

- [ ] **Step 1: Create ZoomSection.swift**

Create `ClockWerk/Editor/ZoomSection.swift`:

```swift
import SwiftUI
import CoreMedia

/// Inspector "Zoom" section. Two states:
///  - No selection: header + (4.C-placeholder for "Add Zoom") + list of all blocks.
///  - Selected: per-block controls (zoom-level slider, focus point display,
///    source label, Delete button).
@MainActor
struct ZoomSection: View {
    @ObservedObject var viewModel: EditorViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Zoom").font(.headline)

            if let selected = viewModel.selectedZoomBlock {
                selectedView(for: selected)
            } else {
                listView
            }
        }
    }

    // MARK: - No selection (list)

    private var listView: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 4.C will replace this disabled stub with a working "Add Zoom at playhead"
            // button. Leaving it as a non-functional placeholder keeps the inspector
            // layout stable in the meantime.
            Button("Add Zoom at playhead") { /* wired in Plan 4.C */ }
                .disabled(true)
                .controlSize(.small)

            if viewModel.project.zoomBlocks.isEmpty {
                Text("No zoom blocks. Auto-detection runs once on first open; this recording had no eligible clicks.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(viewModel.project.zoomBlocks) { block in
                    blockListRow(for: block)
                }
            }
        }
    }

    @ViewBuilder
    private func blockListRow(for block: ZoomBlock) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(block.source == .auto ? Color.purple : Color.orange)
                .frame(width: 8, height: 8)
            Text(timeRangeText(start: block.startTime, end: block.endTime))
                .font(.caption.monospacedDigit())
            Spacer()
            Text(String(format: "%.1f×", block.zoomLevel))
                .font(.caption)
                .foregroundStyle(.secondary)
            Button {
                viewModel.deleteZoomBlock(block.id)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            viewModel.selectedZoomBlockID = block.id
        }
    }

    // MARK: - Selected (controls)

    @ViewBuilder
    private func selectedView(for block: ZoomBlock) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(timeRangeText(start: block.startTime, end: block.endTime))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Done") {
                    viewModel.selectedZoomBlockID = nil
                }.controlSize(.small)
            }

            // Zoom level slider — uses begin/change/end so the whole drag is one undo.
            HStack {
                Text("Level").font(.callout).frame(width: 60, alignment: .leading)
                Slider(value: zoomLevelBinding(for: block),
                       in: 1.0...8.0,
                       onEditingChanged: { editing in
                           if editing { viewModel.beginMutation("Change Zoom Level") }
                           else { viewModel.endMutation() }
                       })
                Text(String(format: "%.1f×", block.zoomLevel))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 40, alignment: .trailing)
            }

            // Focus point: read-only display (v1). For multi-keyframe blocks
            // shows "auto-tracked" since the focus animates over the block.
            focusPointDisplay(for: block)

            // Source label
            HStack {
                Text("Source").font(.callout).frame(width: 60, alignment: .leading)
                Text(block.source == .auto ? "Auto-detected" : "Manual")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // Delete
            Button(role: .destructive) {
                viewModel.deleteZoomBlock(block.id)
            } label: {
                Label("Delete", systemImage: "trash")
            }
            .controlSize(.small)
        }
    }

    @ViewBuilder
    private func focusPointDisplay(for block: ZoomBlock) -> some View {
        HStack(alignment: .top) {
            Text("Focus").font(.callout).frame(width: 60, alignment: .leading)
            if block.focusKeyframes.count > 1 {
                Text("Auto-tracked (\(block.focusKeyframes.count) points)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if let kf = block.focusKeyframes.first {
                Text(String(format: "X %.2f · Y %.2f", kf.point.x, kf.point.y))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            } else {
                Text("—").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Bindings

    /// Slider binding routed through `viewModel.change` so live drag updates the
    /// preview frame-by-frame without registering an undo entry per slider tick.
    /// The `beginMutation` / `endMutation` calls in `onEditingChanged` wrap the
    /// whole drag in one undo.
    private func zoomLevelBinding(for block: ZoomBlock) -> Binding<Double> {
        Binding(
            get: { block.zoomLevel },
            set: { newValue in
                viewModel.change { project in
                    if let idx = project.zoomBlocks.firstIndex(where: { $0.id == block.id }) {
                        var updated = project.zoomBlocks[idx]
                        updated.zoomLevel = newValue
                        project.zoomBlocks[idx] = updated
                    }
                }
            }
        )
    }

    // MARK: - Formatting

    private func timeRangeText(start: CMTime, end: CMTime) -> String {
        "\(formatSeconds(CMTimeGetSeconds(start))) – \(formatSeconds(CMTimeGetSeconds(end)))"
    }

    private func formatSeconds(_ seconds: Double) -> String {
        let total = Int(seconds.rounded(.down))
        let mins = total / 60
        let secs = total % 60
        let hundredths = Int((seconds - Double(total)) * 100)
        return String(format: "%02d:%02d.%02d", mins, secs, hundredths)
    }
}
```

- [ ] **Step 2: Build (without yet wiring into InspectorView)**

Run: `xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -derivedDataPath build build 2>&1 | tail -5`

Expected: `** BUILD SUCCEEDED **`. (We aren't visible-testing this yet — InspectorView still doesn't include the section. Visual verification happens in the next task.)

- [ ] **Step 3: Commit**

```bash
git add ClockWerk/Editor/ZoomSection.swift
git commit -m "ZoomSection: inspector view with list + selected-block controls"
```

---

### Task 9: InspectorView — insert ZoomSection

Slot `ZoomSection` between `ShapeSection` and `AudioSection`.

**Files:**
- Modify: `ClockWerk/Editor/InspectorView.swift`

- [ ] **Step 1: Insert the section**

In `ClockWerk/Editor/InspectorView.swift`, replace the `VStack(alignment: .leading, spacing: 24) { ... }` body with:

```swift
            VStack(alignment: .leading, spacing: 24) {
                BackgroundSection(viewModel: viewModel)
                Divider()
                ShapeSection(viewModel: viewModel)
                Divider()
                ZoomSection(viewModel: viewModel)
                Divider()
                AudioSection(viewModel: viewModel)
            }
```

- [ ] **Step 2: Build & verify visually**

Run: `pkill -f ClockWerk; xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -derivedDataPath build build 2>&1 | tail -3 && open build/Build/Products/Debug/ClockWerk.app`

Expected: `** BUILD SUCCEEDED **`. App launches. Open a bundle. Inspector now shows Background / Shape / Zoom / Audio. With no block selected, Zoom shows a disabled "Add Zoom at playhead" button followed by a list of auto-detected blocks (purple dots) with delete buttons. Click a block in the timeline → Zoom section switches to per-block controls (Level slider, Focus display, Source label, Delete button). Click "Done" → back to the list view. Drag the Level slider → preview re-zooms live; release → one undo entry.

- [ ] **Step 3: Commit**

```bash
git add ClockWerk/Editor/InspectorView.swift
git commit -m "InspectorView: insert ZoomSection between Shape and Audio"
```

---

### Task 10: ZoomTrackRow — Delete key removes selected block

When the zoom track has keyboard focus and the user presses Delete (or Backspace), the currently-selected block is removed via the existing `deleteZoomBlock` (so undo works).

**Files:**
- Modify: `ClockWerk/Editor/ZoomTrackRow.swift`

- [ ] **Step 1: Make the track focusable and listen for Delete**

In `ClockWerk/Editor/ZoomTrackRow.swift`, find the outer `.frame(height: Self.height)` modifier at the end of the `body` GeometryReader. Replace that closing chain:

```swift
        }
        .frame(height: Self.height)
    }
```

with:

```swift
        }
        .frame(height: Self.height)
        .focusable()
        .onKeyPress(.delete) {
            if let id = viewModel.selectedZoomBlockID {
                viewModel.deleteZoomBlock(id)
                return .handled
            }
            return .ignored
        }
        .onKeyPress(.deleteForward) {
            if let id = viewModel.selectedZoomBlockID {
                viewModel.deleteZoomBlock(id)
                return .handled
            }
            return .ignored
        }
    }
```

Note: `.delete` covers the macOS Backspace key (which is what most users will press); `.deleteForward` covers the fn-Delete / forward-delete variant.

- [ ] **Step 2: Build & verify**

Run: `pkill -f ClockWerk; xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -derivedDataPath build build 2>&1 | tail -3 && open build/Build/Products/Debug/ClockWerk.app`

Expected: `** BUILD SUCCEEDED **`. Click a zoom block to select it (the timeline row now has focus because of the click hit). Press Delete (Backspace) → the block disappears. Cmd-Z restores it.

- [ ] **Step 3: Commit**

```bash
git add ClockWerk/Editor/ZoomTrackRow.swift
git commit -m "ZoomTrackRow: Delete/Backspace removes selected block"
```

---

### Task 11: Selection clearing on block deletion via the timeline pill's delete

A subtle bug check: if the user deletes a block via the inspector's row-Delete (the trash icon next to a row in the no-selection list view), there's no selection to clear so this is fine. But if they delete via the *selected* state's Delete button while a different block becomes the "next" thing visually, we want a sensible behavior: `deleteZoomBlock` already nils out `selectedZoomBlockID` when matching. Verify with an automated test.

**Files:**
- Test: `ClockWerkTests/EditorViewModelTests.swift` (append)

- [ ] **Step 1: Write the failing test**

Append to `ClockWerkTests/EditorViewModelTests.swift`:

```swift
    func test_deleteZoomBlock_unselectedID_leavesSelectionAlone() throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        let (recording, project) = try BundleReader.load(bundle)
        let vm = try EditorViewModel(recording: recording, project: project, debounceSeconds: 10)
        vm.attachUndoManager(UndoManager())

        let mkBlock = { (start: Double, end: Double) -> ZoomBlock in
            ZoomBlock(
                id: UUID(),
                startTime: CMTime(seconds: start, preferredTimescale: 600),
                endTime: CMTime(seconds: end, preferredTimescale: 600),
                easeInDuration: CMTime(seconds: 0.4, preferredTimescale: 600),
                easeOutDuration: CMTime(seconds: 0.6, preferredTimescale: 600),
                zoomLevel: 2.0,
                focusKeyframes: [FocusKeyframe(time: CMTime(seconds: start, preferredTimescale: 600), point: CGPoint(x: 0.5, y: 0.5))],
                source: .manual
            )
        }
        let a = mkBlock(1, 3)
        let b = mkBlock(5, 7)
        vm.project.zoomBlocks = [a, b]
        vm.selectedZoomBlockID = a.id

        vm.deleteZoomBlock(b.id) // delete the *other* block

        XCTAssertEqual(vm.project.zoomBlocks.count, 1)
        XCTAssertEqual(vm.project.zoomBlocks[0].id, a.id)
        XCTAssertEqual(vm.selectedZoomBlockID, a.id, "deleting an unrelated block must not change the current selection")
    }
```

- [ ] **Step 2: Run the test to verify it passes**

Run: `xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -derivedDataPath build test -only-testing:ClockWerkTests/EditorViewModelTests/test_deleteZoomBlock_unselectedID_leavesSelectionAlone GENERATE_INFOPLIST_FILE=YES 2>&1 | grep -E "Executed|FAILED|error:" | tail -3`

Expected: `Executed 1 test, with 0 failures (...)`. The existing implementation already handles this case correctly (the `if selectedZoomBlockID == id` guard); this test prevents future regressions.

- [ ] **Step 3: Commit**

```bash
git add ClockWerkTests/EditorViewModelTests.swift
git commit -m "EditorViewModelTests: deleting an unrelated zoom block preserves selection"
```

---

### Task 12: Full test run + final build

Make sure everything still passes before the manual QA round.

- [ ] **Step 1: Run the full test bundle**

Run: `xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -derivedDataPath build test -only-testing:ClockWerkTests GENERATE_INFOPLIST_FILE=YES 2>&1 | grep -E "Executed|FAILED|error:" | tail -5`

Expected: `Executed N tests, with 0 failures (...)`. If any test fails, fix before proceeding.

- [ ] **Step 2: Final clean rebuild**

Run: `pkill -f ClockWerk; xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -derivedDataPath build build 2>&1 | tail -5`

Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Launch the app**

Run: `open build/Build/Products/Debug/ClockWerk.app`

---

### Task 13: Manual QA + sign-off

Walk through every interaction. None of these are automated. Mark each item.

**Setup:** Open a previously-recorded `.clockwerk` bundle that has at least 2 auto-detected zoom blocks (record a 10-15s clip with deliberate clicks in 3+ regions if needed).

- [ ] **Layout:** Two stacked rows visible at the bottom — trim handles on top (44pt), zoom blocks below (32pt). The playhead is a continuous-looking vertical line through both rows.

- [ ] **Auto blocks display:** All auto-detected blocks appear as purple rectangles in the zoom row, positioned by their start/end times.

- [ ] **Tap to select:** Tapping a zoom block draws a white outline around it. The inspector's Zoom section switches from the list view to the per-block controls view.

- [ ] **Background tap deselects:** Tapping the dark capsule of the zoom row outside any block clears the selection — inspector switches back to the list view.

- [ ] **List view → row tap selects:** With nothing selected, tapping a row in the inspector's Zoom list selects that block on the timeline.

- [ ] **List view → trash icon deletes:** Clicking the trash icon in a list row removes that block. Cmd-Z restores it.

- [ ] **Drag body:** Press in the middle of a zoom block and drag horizontally. Block translates; its duration is preserved; it clamps at 0 and at the recording duration. Release. Cmd-Z reverts the entire drag as one undo entry.

- [ ] **Drag left edge:** Press in the leftmost ~8pt of a block and drag. Only `startTime` moves; the right edge stays. Block can't shrink below 0.5s. Cmd-Z reverts.

- [ ] **Drag right edge:** Same on the right edge. Only `endTime` moves; block can't extend past `recording.duration`. Cmd-Z reverts.

- [ ] **Zoom level slider:** Select a block. Drag the Level slider from 2.0× toward 4.0×. Preview re-zooms in real time. Release. Cmd-Z reverts to the original level in one step (not per-tick).

- [ ] **Slider extreme:** Drag Level all the way to 8.0× — slider doesn't go further (range cap). Drag back to 1.0× — block effectively disables zoom.

- [ ] **Focus point display:** For an auto block (multi-keyframe) the Focus row reads "Auto-tracked (N points)". For a single-keyframe block (none in v1 unless manually constructed) it reads "X 0.50 · Y 0.50" style coords.

- [ ] **Source label:** Auto blocks show "Auto-detected"; manual blocks (none until 4.C) would show "Manual".

- [ ] **Delete button (selected view):** Click Delete in the per-block controls. Block disappears; inspector returns to list view. Cmd-Z restores it (block reappears, but the inspector remains in list view — that's acceptable v1 behavior).

- [ ] **Keyboard Delete:** Select a block via timeline tap, then press Backspace. Block disappears. Cmd-Z restores it.

- [ ] **Done button:** With a block selected, click Done. Selection clears; inspector returns to list view; block remains highlighted-or-not? It should *not* be highlighted anymore (selection cleared).

- [ ] **Undo stack with mixed actions:** Do: tap block A to select → drag A right by 1s → drag Level slider to 3× → click Delete. Then Cmd-Z four times in a row. Each step reverses one action in reverse order: Delete → Level change → Drag move → no-op (selection-change isn't an undo entry, which is fine). The Edit menu reflects the next undo's name ("Move Zoom", etc.).

- [ ] **Cmd-Shift-Z (redo):** After undoing back to original, press Cmd-Shift-Z repeatedly. Each redo replays in forward order.

- [ ] **Persist round-trip:** Close the editor window (saves edits.json). Reopen the bundle. All zoom blocks are at the positions/levels you last left them.

- [ ] **Playback during edits:** While playing back, drag a zoom block on the timeline. The preview's zoom transitions reflect the new timing the moment you release (and during drag, since the @Published binding fires per change).

- [ ] **Export still works:** Export to MP4 — the rendered video reflects the current zoom block configuration.

- [ ] **Final commit / message** (only if you made any tweaks during QA — otherwise skip):

```bash
# (if any UX tweaks were needed)
git add -p
git commit -m "Plan 4.B: manual QA polish — <one-line description>"
```
