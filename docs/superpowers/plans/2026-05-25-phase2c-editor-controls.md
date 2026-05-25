# Phase 2.C — Editor Controls + Persistence Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Turn the placeholder editor (Plan 2.B) into a real editor. Add transport (play/pause/scrub), timeline with trim handles, and the right-side inspector with Background tabs, Shape controls, and Audio sliders. Edits auto-save to `edits.json` inside the bundle with a 1-second debounce.

**Architecture:** Introduce `EditorViewModel` as the `@MainActor ObservableObject` owning a mutable `@Published var project`. The existing `EditorView` is restructured into a 3-row layout: title bar + (preview / inspector) HStack + (transport + timeline) VStack. Each child view binds to a slice of `viewModel.project`. The view model debounces saves: any project mutation schedules a 1s timer that calls `EditsWriter.save`; window close calls `saveImmediately()`.

**Tech Stack:** SwiftUI (Bindings, ColorPicker, LazyVGrid, Slider, Picker), AppKit (NSOpenPanel for image upload, NSWorkspace for security-scoped bookmarks), Combine (debounce), CoreMedia.

**Reference spec:** `docs/superpowers/specs/2026-05-25-phase2-editor-design.md` (§4.5 Editor UI, §5.2 editor steady-state, §5.8 persistence).

---

## File map

```
ClockWerk/
└── Editor/
    ├── EditorViewModel.swift            NEW — @MainActor ObservableObject + debounced save
    ├── EditorView.swift                 MODIFY — restructured layout, binds to view model
    ├── EditorWindowController.swift     MODIFY — owns EditorViewModel, flushes save on close
    ├── TransportControls.swift          NEW — play/pause/scrub buttons + time label
    ├── TimelineView.swift               NEW — single-track timeline w/ trim handles + playhead
    ├── InspectorView.swift              NEW — vertical container for 3 sections
    ├── BackgroundSection.swift          NEW — 4 tabs (Wallpaper/Gradient/Color/Image) + blur slider
    ├── ShapeSection.swift               NEW — padding / corner radius / shadow controls
    └── AudioSection.swift               NEW — mic + system audio sliders
```

No test files in this plan — the inspector and timeline are visual SwiftUI views that benefit more from manual QA than from XCTest. The `EditorViewModel`'s save-debounce logic gets a small unit test.

---

## Task index

| # | Task |
|---|------|
| 1 | `EditorViewModel` + debounced save + small test |
| 2 | Refactor `EditorView` to use `EditorViewModel` + 3-row layout (placeholders) |
| 3 | `TransportControls` (play/pause/seek buttons + time label) |
| 4 | `TimelineView` (track + trim handles + playhead, drag interactions) |
| 5 | `ShapeSection` (padding / corner radius / shadow) |
| 6 | `AudioSection` (mic + system audio sliders) |
| 7 | `BackgroundSection` (4 tabs + blur slider) |
| 8 | `InspectorView` (wires the three sections together) |
| 9 | `EditorWindowController` saves on close + manual QA + sign-off |

---

### Task 1: `EditorViewModel` with debounced save

**Files:**
- Create: `ClockWerk/Editor/EditorViewModel.swift`
- Create: `ClockWerkTests/EditorViewModelTests.swift`

`EditorViewModel` is the editor's single source of truth. It owns the `Recording`, the mutable `Project`, the `PlaybackController`, the `Compositor`, and the `VideoFrameSource`. It auto-saves the project to `edits.json` 1 second after the last mutation.

- [ ] **Step 1: Write failing tests for the debounce behavior**

Create `ClockWerkTests/EditorViewModelTests.swift`:

```swift
import XCTest
import CoreMedia
@testable import ClockWerk

@MainActor
final class EditorViewModelTests: XCTestCase {

    var tmpDir: URL!

    override func setUpWithError() throws {
        tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("EditorViewModelTests-\(UUID())")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tmpDir)
    }

    func test_saveImmediately_writesEditsJson() async throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        let (recording, project) = try BundleReader.load(bundle)
        let vm = try EditorViewModel(recording: recording, project: project, debounceSeconds: 1.0)

        vm.project.padding = 0.15
        vm.saveImmediately()

        let editsURL = bundle.appendingPathComponent("edits.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: editsURL.path), "edits.json must be written after saveImmediately()")
        let decoded = try Project.decoder.decode(Project.self, from: try Data(contentsOf: editsURL))
        XCTAssertEqual(decoded.padding, 0.15, accuracy: 0.0001)
    }

    func test_mutatingProject_schedulesDebouncedSave() async throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        let (recording, project) = try BundleReader.load(bundle)
        let vm = try EditorViewModel(recording: recording, project: project, debounceSeconds: 0.15)

        vm.project.padding = 0.10
        XCTAssertFalse(FileManager.default.fileExists(atPath: bundle.appendingPathComponent("edits.json").path),
                       "save should not have fired yet")

        // Wait past debounce
        try await Task.sleep(nanoseconds: 350_000_000)

        XCTAssertTrue(FileManager.default.fileExists(atPath: bundle.appendingPathComponent("edits.json").path),
                      "save should have fired by now")
    }

    func test_multipleMutations_coalesceIntoOneSave() async throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        let (recording, project) = try BundleReader.load(bundle)
        let vm = try EditorViewModel(recording: recording, project: project, debounceSeconds: 0.2)

        vm.project.padding = 0.05
        try await Task.sleep(nanoseconds: 50_000_000)
        vm.project.padding = 0.10
        try await Task.sleep(nanoseconds: 50_000_000)
        vm.project.padding = 0.15

        // After the third mutation we still haven't crossed 0.2s since the last edit;
        // file should still not exist.
        XCTAssertFalse(FileManager.default.fileExists(atPath: bundle.appendingPathComponent("edits.json").path))

        // Wait past debounce
        try await Task.sleep(nanoseconds: 400_000_000)

        let editsURL = bundle.appendingPathComponent("edits.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: editsURL.path))
        let decoded = try Project.decoder.decode(Project.self, from: try Data(contentsOf: editsURL))
        XCTAssertEqual(decoded.padding, 0.15, accuracy: 0.0001, "only the latest value should be persisted")
    }
}
```

- [ ] **Step 2: Run tests, expect compile failure**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test 2>&1 | tail -5
```

- [ ] **Step 3: Implement `EditorViewModel.swift`**

Create `ClockWerk/Editor/EditorViewModel.swift`:

```swift
import Foundation
import Combine
import CoreMedia
import os

@MainActor
final class EditorViewModel: ObservableObject {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "editorViewModel")

    let recording: Recording
    @Published var project: Project {
        didSet { scheduleSave() }
    }

    let playback: PlaybackController
    let compositor: Compositor
    let resources: RenderResources
    let frameSource: VideoFrameSource

    private let debounceSeconds: TimeInterval
    private var saveTask: Task<Void, Never>?
    private var didSaveAtLeastOnce = false

    init(recording: Recording, project: Project, debounceSeconds: TimeInterval = 1.0) throws {
        self.recording = recording
        self.project = project
        self.debounceSeconds = debounceSeconds

        let res = try RenderResources()
        self.resources = res
        self.compositor = Compositor(resources: res)
        self.playback = PlaybackController(
            clock: RealPlaybackClock(),
            trim: project.trim,
            duration: recording.duration
        )
        self.frameSource = VideoFrameSource(assetURL: recording.videoURL)
    }

    // MARK: - Persistence

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            guard let self = self else { return }
            try? await Task.sleep(nanoseconds: UInt64(self.debounceSeconds * 1_000_000_000))
            if Task.isCancelled { return }
            self.save()
        }
    }

    func saveImmediately() {
        saveTask?.cancel()
        saveTask = nil
        save()
    }

    private func save() {
        do {
            try EditsWriter.save(project, to: recording.bundleURL)
            didSaveAtLeastOnce = true
            Self.logger.info("edits.json saved")
        } catch {
            Self.logger.error("save failed: \(String(describing: error), privacy: .public)")
        }
    }

    deinit {
        saveTask?.cancel()
    }
}
```

- [ ] **Step 4: Run tests; expect all pass**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test 2>&1 | grep -E "EditorViewModel|Executed" | tail -10
```
Expect 3 tests, 0 failures.

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Editor/EditorViewModel.swift ClockWerkTests/EditorViewModelTests.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 1 (2.C): EditorViewModel with debounced edits.json save"
```

---

### Task 2: Refactor `EditorView` to use `EditorViewModel` + 3-row layout

**Files:**
- Modify: `ClockWerk/Editor/EditorView.swift`

Replace the simple ZStack with a real layout:

```
┌─────────────────────────────────────────────────────────┐
│ TitleBar (recording name)                               │
├──────────────────────────────────┬──────────────────────┤
│                                  │                      │
│   MetalPreviewView (canvas)      │   InspectorView      │
│                                  │                      │
│                                  │   (placeholder)      │
├──────────────────────────────────┴──────────────────────┤
│ TransportControls (placeholder)                         │
│ TimelineView      (placeholder)                         │
└─────────────────────────────────────────────────────────┘
```

The inspector / transport / timeline are placeholders for this task — they're built out in tasks 3-8. This task just gets the layout right.

- [ ] **Step 1: Replace `EditorView.swift` contents**

```swift
import SwiftUI
import Metal
import CoreMedia
import CoreVideo

@MainActor
struct EditorView: View {
    @ObservedObject var viewModel: EditorViewModel
    @State private var currentFrame: CVPixelBuffer?

    var body: some View {
        VStack(spacing: 0) {
            // Title bar (very basic for now)
            HStack {
                Text(viewModel.recording.bundleURL.deletingPathExtension().lastPathComponent)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Export") { /* Plan 2.D */ }
                    .disabled(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color(NSColor.windowBackgroundColor))

            Divider()

            // Main: preview + inspector
            HStack(spacing: 0) {
                ZStack {
                    Color.black
                    MetalPreviewView(device: viewModel.resources.device) { [project = viewModel.project, recording = viewModel.recording, compositor = viewModel.compositor, currentTime = viewModel.playback.currentTime, currentFrame] texture, drawableSize in
                        let canvas = Canvas.build(from: project, recording: recording, videoFrame: currentFrame)
                        compositor.render(canvas, time: currentTime, into: texture)
                    }
                }
                .frame(minWidth: 600, minHeight: 360)

                Divider()

                InspectorView(viewModel: viewModel)
                    .frame(width: 280)
            }

            Divider()

            // Transport + timeline
            VStack(spacing: 0) {
                TransportControls(playback: viewModel.playback)
                    .padding(.vertical, 8)
                TimelineView(viewModel: viewModel)
                    .frame(height: 56)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
            }
            .background(Color(NSColor.windowBackgroundColor))
        }
        .frame(minWidth: 980, minHeight: 600)
        .task(id: viewModel.playback.currentTime) {
            do {
                currentFrame = try await viewModel.frameSource.frame(at: viewModel.playback.currentTime)
            } catch { }
        }
    }
}
```

- [ ] **Step 2: Add placeholder stubs for the new views** so the build compiles before we implement them properly in subsequent tasks. Create these as one-liner placeholder files:

`ClockWerk/Editor/TransportControls.swift`:
```swift
import SwiftUI

struct TransportControls: View {
    @ObservedObject var playback: PlaybackController
    var body: some View { Text("Transport").font(.caption).foregroundStyle(.secondary) }
}
```

`ClockWerk/Editor/TimelineView.swift`:
```swift
import SwiftUI

struct TimelineView: View {
    @ObservedObject var viewModel: EditorViewModel
    var body: some View {
        Rectangle().fill(Color(NSColor.controlBackgroundColor)).cornerRadius(4)
    }
}
```

`ClockWerk/Editor/InspectorView.swift`:
```swift
import SwiftUI

struct InspectorView: View {
    @ObservedObject var viewModel: EditorViewModel
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Inspector").font(.headline)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
```

`ClockWerk/Editor/BackgroundSection.swift` (empty placeholder for now):
```swift
import SwiftUI

struct BackgroundSection: View {
    @ObservedObject var viewModel: EditorViewModel
    var body: some View { EmptyView() }
}
```

`ClockWerk/Editor/ShapeSection.swift`:
```swift
import SwiftUI

struct ShapeSection: View {
    @ObservedObject var viewModel: EditorViewModel
    var body: some View { EmptyView() }
}
```

`ClockWerk/Editor/AudioSection.swift`:
```swift
import SwiftUI

struct AudioSection: View {
    @ObservedObject var viewModel: EditorViewModel
    var body: some View { EmptyView() }
}
```

- [ ] **Step 3: Update `EditorWindowController` to use `EditorViewModel`**

Read the existing `EditorWindowController.swift` and replace its internal state setup with the view model. The init now constructs `EditorViewModel` and passes it to `EditorView`.

Updated `init`:
```swift
init(recording: Recording, project: Project) throws {
    self.viewModel = try EditorViewModel(recording: recording, project: project)
    self.recording = recording
}
```

Replace the `EditorView(recording:project:resources:compositor:playback:frameSource:)` call site with `EditorView(viewModel: viewModel)`.

Remove the now-unused stored properties (`resources`, `compositor`, `playback`, `frameSource`, `project`) — they all live on the view model now. Keep `recording` (it's used for the window title).

- [ ] **Step 4: Build**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -5
```
Expect `** BUILD SUCCEEDED **`.

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Editor/EditorView.swift ClockWerk/Editor/EditorWindowController.swift \
        ClockWerk/Editor/TransportControls.swift ClockWerk/Editor/TimelineView.swift \
        ClockWerk/Editor/InspectorView.swift ClockWerk/Editor/BackgroundSection.swift \
        ClockWerk/Editor/ShapeSection.swift ClockWerk/Editor/AudioSection.swift \
        ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 2 (2.C): refactor EditorView to use EditorViewModel + 3-row layout with placeholders"
```

---

### Task 3: `TransportControls`

**Files:**
- Modify: `ClockWerk/Editor/TransportControls.swift`

Three buttons (skip-back, play/pause, skip-forward) + a small time label "00:03 / 00:10". Spacebar toggles play.

- [ ] **Step 1: Replace `TransportControls.swift`**

```swift
import SwiftUI
import CoreMedia

@MainActor
struct TransportControls: View {
    @ObservedObject var playback: PlaybackController

    var body: some View {
        HStack(spacing: 16) {
            Spacer()
            Button(action: { playback.seek(to: playback.trim.inTime) }) {
                Image(systemName: "backward.end.fill").imageScale(.medium)
            }
            .buttonStyle(.borderless)
            .help("Jump to start")

            Button(action: { playback.togglePlay() }) {
                Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                    .imageScale(.large)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.borderless)
            .keyboardShortcut(.space, modifiers: [])
            .help(playback.isPlaying ? "Pause" : "Play")

            Button(action: { playback.seek(to: playback.trim.outTime) }) {
                Image(systemName: "forward.end.fill").imageScale(.medium)
            }
            .buttonStyle(.borderless)
            .help("Jump to end")

            Text(timeLabel)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(minWidth: 90, alignment: .center)
            Spacer()
        }
    }

    private var timeLabel: String {
        let cur = CMTimeGetSeconds(playback.currentTime)
        let total = CMTimeGetSeconds(playback.trim.duration)
        return "\(format(cur)) / \(format(total))"
    }

    private func format(_ s: Double) -> String {
        guard s.isFinite, s >= 0 else { return "00:00" }
        let total = Int(s.rounded(.down))
        let m = total / 60
        let sec = total % 60
        return String(format: "%02d:%02d", m, sec)
    }
}
```

- [ ] **Step 2: Build + relaunch**

```bash
pkill -9 -f ClockWerk 2>/dev/null
while pgrep -f ClockWerk >/dev/null; do sleep 0.2; done
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -3
open -n ~/Library/Developer/Xcode/DerivedData/ClockWerk-ahjhzrvpsyvdfkfqaiomfjreqpkd/Build/Products/Debug/ClockWerk.app
```

- [ ] **Step 3: Commit**

```bash
git add ClockWerk/Editor/TransportControls.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 3 (2.C): TransportControls with play/pause/skip + time label"
```

---

### Task 4: `TimelineView` (track + trim handles + playhead)

**Files:**
- Modify: `ClockWerk/Editor/TimelineView.swift`

A horizontal track showing the full recording duration. Visual elements:
- Background track (the full recording's duration)
- A highlighted band between the two trim handles (the kept region)
- Two draggable trim handles (left = in, right = out)
- A vertical playhead line at `playback.currentTime`
- Click on the track jumps the playhead

- [ ] **Step 1: Replace `TimelineView.swift`**

```swift
import SwiftUI
import CoreMedia

@MainActor
struct TimelineView: View {
    @ObservedObject var viewModel: EditorViewModel

    @State private var draggingHandle: HandleSide?

    private enum HandleSide { case `in`, out }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let durationSeconds = CMTimeGetSeconds(viewModel.recording.duration)
            let inFraction  = fractionFor(viewModel.project.trim.inTime, duration: durationSeconds)
            let outFraction = fractionFor(viewModel.project.trim.outTime, duration: durationSeconds)
            let playheadFraction = fractionFor(viewModel.playback.currentTime, duration: durationSeconds)

            ZStack(alignment: .leading) {
                // Background track
                Capsule()
                    .fill(Color(NSColor.controlBackgroundColor))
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
                viewModel.playback.seek(to: t)
            }
        }
    }

    @ViewBuilder
    private func handleView() -> some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(Color.white)
            .frame(width: 12, height: 56)
            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
    }

    private func handleDragGesture(side: HandleSide, width: CGFloat, duration: Double) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let frac = min(max(value.location.x / width, 0), 1)
                let t = CMTime(seconds: frac * duration, preferredTimescale: 600)
                var trim = viewModel.project.trim
                switch side {
                case .in:
                    let newIn = min(t, CMTimeSubtract(trim.outTime, CMTime(seconds: 1, preferredTimescale: 600)))
                    trim.inTime = max(.zero, newIn)
                case .out:
                    let maxOut = CMTime(seconds: duration, preferredTimescale: 600)
                    let newOut = max(t, CMTimeAdd(trim.inTime, CMTime(seconds: 1, preferredTimescale: 600)))
                    trim.outTime = min(maxOut, newOut)
                }
                viewModel.project.trim = trim
                viewModel.playback.updateTrim(trim)
            }
    }

    private func fractionFor(_ time: CMTime, duration: Double) -> CGFloat {
        guard duration > 0 else { return 0 }
        return CGFloat(min(max(CMTimeGetSeconds(time) / duration, 0), 1))
    }
}
```

- [ ] **Step 2: Build + relaunch**

```bash
pkill -9 -f ClockWerk 2>/dev/null
while pgrep -f ClockWerk >/dev/null; do sleep 0.2; done
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -3
open -n ~/Library/Developer/Xcode/DerivedData/ClockWerk-ahjhzrvpsyvdfkfqaiomfjreqpkd/Build/Products/Debug/ClockWerk.app
```

- [ ] **Step 3: Commit**

```bash
git add ClockWerk/Editor/TimelineView.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 4 (2.C): TimelineView with trim handles + playhead"
```

---

### Task 5: `ShapeSection`

**Files:**
- Modify: `ClockWerk/Editor/ShapeSection.swift`

Three rows in the inspector: padding slider, corner radius slider, shadow controls (toggle + radius + opacity sliders).

- [ ] **Step 1: Replace `ShapeSection.swift`**

```swift
import SwiftUI

@MainActor
struct ShapeSection: View {
    @ObservedObject var viewModel: EditorViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Shape").font(.headline)

            // Padding
            HStack {
                Text("Padding").font(.callout).frame(width: 80, alignment: .leading)
                Slider(value: paddingBinding, in: 0...0.2)
                Button("Reset") { viewModel.project.padding = 0.08 }.controlSize(.small)
            }

            // Corner radius
            HStack {
                Text("Corner").font(.callout).frame(width: 80, alignment: .leading)
                Slider(value: cornerBinding, in: 0...40)
                Button("Reset") { viewModel.project.cornerRadius = 12 }.controlSize(.small)
            }

            // Shadow
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Drop shadow", isOn: shadowEnabledBinding)
                if viewModel.project.shadow.enabled {
                    HStack {
                        Text("Radius").font(.callout).frame(width: 80, alignment: .leading)
                        Slider(value: shadowRadiusBinding, in: 0...64)
                    }
                    HStack {
                        Text("Opacity").font(.callout).frame(width: 80, alignment: .leading)
                        Slider(value: shadowOpacityBinding, in: 0...1)
                    }
                }
            }
        }
    }

    // MARK: - Bindings

    private var paddingBinding: Binding<Double> {
        Binding(get: { viewModel.project.padding },
                set: { viewModel.project.padding = $0 })
    }
    private var cornerBinding: Binding<Double> {
        Binding(get: { viewModel.project.cornerRadius },
                set: { viewModel.project.cornerRadius = $0 })
    }
    private var shadowEnabledBinding: Binding<Bool> {
        Binding(get: { viewModel.project.shadow.enabled },
                set: { viewModel.project.shadow.enabled = $0 })
    }
    private var shadowRadiusBinding: Binding<Double> {
        Binding(get: { viewModel.project.shadow.radius },
                set: { viewModel.project.shadow.radius = $0 })
    }
    private var shadowOpacityBinding: Binding<Double> {
        Binding(get: { viewModel.project.shadow.opacity },
                set: { viewModel.project.shadow.opacity = $0 })
    }
}
```

- [ ] **Step 2: Build + commit**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -3
git add ClockWerk/Editor/ShapeSection.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 5 (2.C): ShapeSection (padding / corner radius / shadow)"
```

---

### Task 6: `AudioSection`

**Files:**
- Modify: `ClockWerk/Editor/AudioSection.swift`

Two rows: mic volume + mute, system audio volume + mute. Disable each row if the corresponding audio file isn't present.

- [ ] **Step 1: Replace `AudioSection.swift`**

```swift
import SwiftUI

@MainActor
struct AudioSection: View {
    @ObservedObject var viewModel: EditorViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Audio").font(.headline)

            // Mic
            audioRow(
                label: "Mic",
                muted: micMutedBinding,
                volume: micVolumeBinding,
                enabled: viewModel.recording.micAudioURL != nil
            )

            // System audio
            audioRow(
                label: "System",
                muted: systemMutedBinding,
                volume: systemVolumeBinding,
                enabled: viewModel.recording.systemAudioURL != nil
            )
        }
    }

    @ViewBuilder
    private func audioRow(label: String, muted: Binding<Bool>, volume: Binding<Double>, enabled: Bool) -> some View {
        HStack {
            Button(action: { muted.wrappedValue.toggle() }) {
                Image(systemName: muted.wrappedValue ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .imageScale(.medium)
            }
            .buttonStyle(.borderless)
            .disabled(!enabled)

            Text(label).font(.callout).frame(width: 60, alignment: .leading)
            Slider(value: volume, in: 0...1.5)
                .disabled(!enabled || muted.wrappedValue)
            Text(String(format: "%.0f%%", volume.wrappedValue * 100))
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)
        }
        .opacity(enabled ? 1 : 0.4)
    }

    // MARK: - Bindings

    private var micMutedBinding: Binding<Bool> {
        Binding(get: { viewModel.project.audio.micMuted },
                set: { viewModel.project.audio.micMuted = $0 })
    }
    private var micVolumeBinding: Binding<Double> {
        Binding(get: { viewModel.project.audio.micVolume },
                set: { viewModel.project.audio.micVolume = $0 })
    }
    private var systemMutedBinding: Binding<Bool> {
        Binding(get: { viewModel.project.audio.systemMuted },
                set: { viewModel.project.audio.systemMuted = $0 })
    }
    private var systemVolumeBinding: Binding<Double> {
        Binding(get: { viewModel.project.audio.systemVolume },
                set: { viewModel.project.audio.systemVolume = $0 })
    }
}
```

- [ ] **Step 2: Build + commit**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -3
git add ClockWerk/Editor/AudioSection.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 6 (2.C): AudioSection (mic + system volume + mute)"
```

---

### Task 7: `BackgroundSection`

**Files:**
- Modify: `ClockWerk/Editor/BackgroundSection.swift`

Four-tab picker (Wallpaper / Gradient / Color / Image) + Background blur slider below.

- [ ] **Step 1: Replace `BackgroundSection.swift`**

```swift
import SwiftUI
import AppKit

@MainActor
struct BackgroundSection: View {
    @ObservedObject var viewModel: EditorViewModel
    @State private var selectedTab: Tab = .gradient

    enum Tab: String, CaseIterable, Identifiable {
        case wallpaper = "Wallpaper"
        case gradient = "Gradient"
        case color = "Color"
        case image = "Image"
        var id: Self { self }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Background").font(.headline)

            Picker("", selection: $selectedTab) {
                ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch selectedTab {
            case .wallpaper: wallpaperGrid
            case .gradient:  gradientGrid
            case .color:     colorPicker
            case .image:     imagePicker
            }

            HStack {
                Text("Blur").font(.callout).frame(width: 60, alignment: .leading)
                Slider(value: blurBinding, in: 0...1)
            }
        }
        .onAppear { selectedTab = tabForCurrentStyle() }
    }

    // MARK: - Wallpaper tab

    private var wallpaperGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
            ForEach(BackgroundLibrary.wallpapers) { wp in
                let isSelected = isSelectedWallpaper(id: wp.id)
                Image(wp.assetCatalogName)
                    .resizable()
                    .aspectRatio(16/9, contentMode: .fill)
                    .frame(height: 36)
                    .clipped()
                    .cornerRadius(4)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
                    )
                    .onTapGesture {
                        viewModel.project.background = .wallpaper(id: wp.id)
                    }
            }
        }
    }

    private func isSelectedWallpaper(id: String) -> Bool {
        if case .wallpaper(let current) = viewModel.project.background { return current == id }
        return false
    }

    // MARK: - Gradient tab

    private var gradientGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
            ForEach(BackgroundLibrary.gradients) { g in
                let isSelected = isSelectedGradient(id: g.id)
                LinearGradient(
                    gradient: Gradient(stops: g.stops.map { Gradient.Stop(color: $0.color.asSwiftUIColor, location: $0.position) }),
                    startPoint: angleToStart(g.angleDegrees),
                    endPoint: angleToEnd(g.angleDegrees)
                )
                .aspectRatio(16/9, contentMode: .fill)
                .frame(height: 36)
                .cornerRadius(4)
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
                )
                .onTapGesture {
                    viewModel.project.background = .gradient(id: g.id)
                }
            }
        }
    }

    private func isSelectedGradient(id: String) -> Bool {
        if case .gradient(let current) = viewModel.project.background { return current == id }
        return false
    }

    private func angleToStart(_ degrees: Double) -> UnitPoint {
        let r = degrees * .pi / 180
        return UnitPoint(x: 0.5 - 0.5 * cos(r), y: 0.5 - 0.5 * sin(r))
    }
    private func angleToEnd(_ degrees: Double) -> UnitPoint {
        let r = degrees * .pi / 180
        return UnitPoint(x: 0.5 + 0.5 * cos(r), y: 0.5 + 0.5 * sin(r))
    }

    // MARK: - Color tab

    private var colorPicker: some View {
        VStack(alignment: .leading) {
            ColorPicker("Background color", selection: colorBinding, supportsOpacity: false)
                .labelsHidden()
        }
    }

    private var colorBinding: Binding<Color> {
        Binding(
            get: {
                if case .color(let r, let g, let b, let a) = viewModel.project.background {
                    return Color(red: r, green: g, blue: b, opacity: a)
                }
                return .black
            },
            set: { newColor in
                // Extract RGBA from the SwiftUI Color via NSColor
                let nsColor = NSColor(newColor).usingColorSpace(.sRGB) ?? .black
                viewModel.project.background = .color(
                    r: Double(nsColor.redComponent),
                    g: Double(nsColor.greenComponent),
                    b: Double(nsColor.blueComponent),
                    a: Double(nsColor.alphaComponent)
                )
            }
        )
    }

    // MARK: - Image tab

    private var imagePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            if case .image = viewModel.project.background {
                Text("Custom image selected").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("No custom image").font(.caption).foregroundStyle(.secondary)
            }
            Button("Choose file…") {
                let panel = NSOpenPanel()
                panel.canChooseFiles = true
                panel.canChooseDirectories = false
                panel.allowsMultipleSelection = false
                panel.allowedContentTypes = [.image]
                if panel.runModal() == .OK, let url = panel.url {
                    if let bookmark = try? url.bookmarkData(options: [.withSecurityScope]) {
                        viewModel.project.background = .image(bookmarkData: bookmark)
                    }
                }
            }
        }
    }

    // MARK: - Tab routing

    private func tabForCurrentStyle() -> Tab {
        switch viewModel.project.background {
        case .wallpaper: return .wallpaper
        case .gradient:  return .gradient
        case .color:     return .color
        case .image:     return .image
        case .none:      return .gradient
        }
    }

    // MARK: - Blur binding

    private var blurBinding: Binding<Double> {
        Binding(get: { viewModel.project.backgroundBlur },
                set: { viewModel.project.backgroundBlur = $0 })
    }
}
```

- [ ] **Step 2: Build + commit**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -3
git add ClockWerk/Editor/BackgroundSection.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 7 (2.C): BackgroundSection with 4 tabs + blur slider"
```

---

### Task 8: `InspectorView`

**Files:**
- Modify: `ClockWerk/Editor/InspectorView.swift`

- [ ] **Step 1: Replace `InspectorView.swift`**

```swift
import SwiftUI

@MainActor
struct InspectorView: View {
    @ObservedObject var viewModel: EditorViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                BackgroundSection(viewModel: viewModel)
                Divider()
                ShapeSection(viewModel: viewModel)
                Divider()
                AudioSection(viewModel: viewModel)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(NSColor.controlBackgroundColor).opacity(0.4))
    }
}
```

- [ ] **Step 2: Build + relaunch**

```bash
pkill -9 -f ClockWerk 2>/dev/null
while pgrep -f ClockWerk >/dev/null; do sleep 0.2; done
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -3
open -n ~/Library/Developer/Xcode/DerivedData/ClockWerk-ahjhzrvpsyvdfkfqaiomfjreqpkd/Build/Products/Debug/ClockWerk.app
```

- [ ] **Step 3: Commit**

```bash
git add ClockWerk/Editor/InspectorView.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 8 (2.C): InspectorView wires Background + Shape + Audio sections"
```

---

### Task 9: `EditorWindowController` save-on-close + manual QA

**Files:**
- Modify: `ClockWerk/Editor/EditorWindowController.swift`
- Create: `docs/superpowers/qa/2026-05-25-phase2c-manual-qa.md`

Hook the window close to call `viewModel.saveImmediately()` so debounced edits aren't lost.

- [ ] **Step 1: Update `EditorWindowController` window-close handler**

Find the `WindowDelegate.windowWillClose` callback (or wherever `onClose` is triggered) and call `viewModel.saveImmediately()` BEFORE the existing teardown. Concretely, in the `init`:

```swift
w.delegate = WindowDelegate { [weak self] in
    self?.viewModel.saveImmediately()
    self?.window = nil
    self?.onClose?()
}
```

- [ ] **Step 2: Build + relaunch**

```bash
pkill -9 -f ClockWerk 2>/dev/null
while pgrep -f ClockWerk >/dev/null; do sleep 0.2; done
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -3
open -n ~/Library/Developer/Xcode/DerivedData/ClockWerk-ahjhzrvpsyvdfkfqaiomfjreqpkd/Build/Products/Debug/ClockWerk.app
```

- [ ] **Step 3: Run a full manual loop**

1. Record a 10-second clip
2. Editor opens; preview shows the gradient + video
3. Play / pause via spacebar; jump-to-start and jump-to-end work
4. Drag the trim handles — kept-region highlight updates; playhead clamps within trim; preview clamps on play
5. Open the Background tab; pick a wallpaper — preview updates
6. Switch tabs to Gradient — preview switches to selected gradient
7. Switch to Color — pick a color in the system picker — preview updates
8. Switch to Image — Choose file… → select a PNG — preview updates
9. Drag Padding slider — video rect resizes
10. Drag Corner radius slider — corners change
11. Toggle Drop shadow off and on
12. Adjust mic + system audio sliders (visual only for now — actual mixing happens in 2.D)
13. Close the editor
14. Inspect the `.clockwerk` bundle in Finder: `cat <bundle>/edits.json` — confirm the project state matches what you set
15. Re-open the bundle via the gear menu in the recents window (Phase 1's lightweight Recents) → editor reopens with the SAME state restored

- [ ] **Step 4: Document results**

Create `docs/superpowers/qa/2026-05-25-phase2c-manual-qa.md` with a row per item above, recording PASS/FAIL + notes.

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Editor/EditorWindowController.swift docs/superpowers/qa/2026-05-25-phase2c-manual-qa.md
git commit -m "Task 9 (2.C): save on window close + manual QA — Phase 2.C complete"
```

---

## Self-review

- **Spec coverage**: Tasks 3 (Transport), 4 (Timeline), 5 (Shape), 6 (Audio), 7 (Background), 8 (Inspector) cover §4.5 (Editor UI). Task 1 covers the persistence path from §5.8 (edits.json debounced save). Task 9 covers the close-time flush. Tasks 2 + 8 cover the 3-row layout from §3.
- **Placeholders**: none in production code. Task 2 explicitly creates UI placeholders that subsequent tasks replace — this is intentional and noted.
- **Type consistency**: `EditorViewModel` constructor `(recording:project:debounceSeconds:)` consistent across tasks. `viewModel.project.<field>` access pattern consistent. `viewModel.playback.<method>` consistent.
- **Out of scope reminders** (do not implement in 2.C): no export pipeline (that's 2.D), no audio playback in preview (the sliders only persist values until 2.D actually mixes them), no animated transitions between background changes, no perceptual color reading (sRGB color picker is fine for v1).
