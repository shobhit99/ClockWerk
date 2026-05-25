# ClockWerk Phase 2 — Editor (Open on Stop, Trim, Style, Export)

**Status:** Draft — pending user review
**Date:** 2026-05-25
**Author:** shobhit99 (with claude)
**Phase:** 2 of 10 — replaces the previous "project model + recents UI" Phase 2 scope after a mid-discussion redirect to focus on editing the just-recorded video instead of managing a library of past recordings.

---

## 1. Context

Phase 1 delivered a working capture engine: stop a recording, get a `.clockwerk` bundle on disk. Phase 1 also shipped a basic Recents UI (a list with Reveal-in-Finder buttons) accessible from the gear menu.

The original Phase 2 plan was to upgrade that Recents UI into a polished browse experience (thumbnails, grid layout, batch actions). During brainstorming we redirected: **the user's actual workflow is "stop a recording → immediately edit it"**, not "browse a library of past projects". The recents-polish work is wasted effort until the editor exists. So Phase 2 collapses what was previously planned as Phase 2 (recents UI) and Phase 3 (editor) into one focused deliverable: **the editor that opens on stop**.

This means after Phase 2 ships, the user flow is:

1. Configure the floating toolbar
2. Click Record → countdown → record
3. Click Stop → editor window opens, loaded with the just-finished recording
4. Trim, style, click Export → MP4 written to a chosen location

The Recents UI from Phase 1 stays as-is (small list accessible via the gear menu). It's adequate for now; a polished library view comes back later when there's a real need (Phase 9+ polish).

### Roadmap context

| Phase | Deliverable | Status |
|---|---|---|
| 1 | Capture MVP | ✅ Done |
| 1.5 | Area / region capture | Deferred |
| **2** | **Editor: trim + look & feel + MP4 export** | **This document** |
| 3 | Cursor rendering from metadata track | Future |
| 4 | Zoom system (auto/manual/instant) | Future |
| 5 | Webcam overlay | Future |
| 6 | Audio processing (denoise, normalize, ducking) | Future |
| 7 | Captions + on-device transcription | Future |
| 8 | Text annotations + masking + spotlight | Future |
| 9 | Presets, polish, licensing | Future |
| 10 | iOS device capture + device frames | Future |

Note: the roadmap re-numbered after Phase 2's scope change. Cursor rendering and zoom move down one slot since the editor itself is now the Phase 2 deliverable.

---

## 2. Phase 2 scope (locked-in decisions)

| Decision | Choice | Notes |
|---|---|---|
| Editor entry point | **New `NSWindow` opened on recording stop** | One window per recording. The floating toolbar stays visible so the user can start another recording. Multiple editor windows can coexist. |
| Render architecture | **Metal scene-graph compositor** | One compositor instance shared between preview and export. Per-feature growth (zoom, cursor, text, captions, device frames, etc.) is achieved by adding new `RenderNode` types — no rewrites. |
| Trim | **Single in/out range** | Two handles on the bottom timeline. Multi-segment razor cuts deferred. |
| Canvas aspect ratio | **Fixed 16:9** | Source video is centered and padded inside the 16:9 canvas. Vertical / square / source-match aspects deferred to a later phase. |
| Background | **Four-tab UI: Wallpaper / Gradient / Color / Image** | Wallpaper = preset library grid (10–12 built-in images). Gradient = preset library grid (10–12 built-in linear gradients). Color = solid color via `ColorPicker`. Image = user upload (drag-drop or Open Panel). Plus a **Background blur** slider applied to the chosen background. |
| Shape controls | **Padding, Corner radius, Drop shadow** | Three slider rows under a "Shape" section in the inspector. Each row has a Reset button. |
| Audio mix | **Per-track volume sliders (mic + system audio), mute toggle each** | Both default to 100%. Range 0–150%. Mixed to stereo on export. |
| Export | **MP4 (H.264) at 1080p default** | "Advanced" disclosure for codec (H.264 / HEVC), bitrate, resolution overrides. Export runs offline (faster than realtime). Cancellable. |
| Edits persistence | **`edits.json` inside the `.clockwerk` bundle** | Codable `Project` struct. Auto-saved with 1-second debounce on edits; flushed immediately on window close. |
| Recents UI | **Unchanged from Phase 1** | The gear-menu list still works. A library upgrade comes much later. |

### Explicit non-goals for Phase 2

- No cursor rendering from `cursor.jsonl` (that's a future phase). The video already shows the system cursor.
- No zoom system.
- No webcam overlay.
- No text annotations / captions / masking / spotlight.
- No audio processing (denoise, normalize, ducking).
- No multi-segment / razor-tool editing.
- No vertical / square / custom aspect-ratio export.
- No background video, blur-the-captured-frame background, or transparent background.
- No custom gradient editor (just presets).
- No preset library across recordings (the "save and re-apply a look" feature) — that's Phase 9.
- No menu bar item, app icon polish, code signing, distribution — also Phase 9.
- No upgrade to the Recents UI beyond what Phase 1 shipped.

---

## 3. Architecture

```
┌──────────────────────────────────────────────────────────────────────────────┐
│ Editor window (NSWindow per Recording)                                        │
│                                                                                │
│  ┌──────────────────────────────────────────────────┐  ┌────────────────────┐ │
│  │ Canvas preview                                    │  │ Inspector panel    │ │
│  │  ┌──────────────────────────────────────────┐    │  │  Background        │ │
│  │  │ CAMetalLayer hosted in NSView            │    │  │   Tabs: WP/Grad/   │ │
│  │  │ (real-time 60fps render)                  │    │  │         Color/Img  │ │
│  │  │                                          │    │  │   Blur slider      │ │
│  │  │   [16:9 canvas with bg + video]          │    │  │                    │ │
│  │  │                                          │    │  │  Shape             │ │
│  │  └──────────────────────────────────────────┘    │  │   Padding          │ │
│  └──────────────────────────────────────────────────┘  │   Corner radius    │ │
│                                                          │   Shadow toggle   │ │
│  ┌──────────────────────────────────────────────────┐  │                    │ │
│  │ Transport: ⏮ ⏸/▶ ⏭   00:00 / 00:13              │  │  Audio             │ │
│  └──────────────────────────────────────────────────┘  │   Mic   slider     │ │
│  ┌──────────────────────────────────────────────────┐  │   System slider   │ │
│  │ Timeline (single track)                            │  │                    │ │
│  │  [◀▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▶]      │  └────────────────────┘ │
│  │   ↑ in-handle              out-handle ↑          │                          │
│  └──────────────────────────────────────────────────┘                          │
│                                                                                │
│  Toolbar: [Project name]                              [Export]                │
└──────────────────────────────────────────────────────────────────────────────┘
```

### Core types

```
EditorWindowController                  // one NSWindow per open Recording
 ├── EditorViewModel                    // @MainActor ObservableObject
 │    ├── Recording                     // immutable bundle data
 │    ├── Project                       // mutable edit state (@Published)
 │    ├── PlaybackController            // play/pause/scrub, currentTime
 │    ├── Compositor                    // Metal renderer
 │    ├── VideoFrameSource              // AVAssetReader wrapper
 │    └── EditsWriter                   // debounced edits.json save
 │
 ├── EditorView (SwiftUI)
 │    ├── ToolbarView                   // name + export button
 │    ├── HStack:
 │    │    ├── MetalPreviewView         // CAMetalLayer in an NSViewRepresentable
 │    │    └── InspectorView
 │    │         ├── BackgroundSection
 │    │         ├── ShapeSection
 │    │         └── AudioSection
 │    └── VStack:
 │         ├── TransportControls
 │         └── TimelineView
 │
 └── ExportPipeline (on-demand)         // actor, runs offline encode
```

### Render flow — preview

```
CADisplayLink tick (main thread):
  → currentTime advances or holds (PlaybackController)
  → frame = await VideoFrameSource.frame(at: currentTime)
  → canvas.videoNode.currentFrame = frame
  → Compositor.render(canvas, time:, viewport:, into: metalLayer.drawable)
  → drawable.present()
```

### Render flow — export

```
For t = trim.in to trim.out, stepping by 1/fps:
  → frame = VideoFrameSource.frame(at: t)
  → Compositor.render(canvas (with this frame), time: t, viewport: exportSize, into: pooledMTLTexture)
  → CVPixelBuffer bridged from texture's IOSurface
  → AVAssetWriterInputPixelBufferAdaptor.append(buffer, withPresentationTime: t - trim.in)

In parallel:
  AudioExportMixer (AVAudioEngine offline render) → PCM samples → AVAssetWriter audio input

Both Tasks coordinate via the shared AVAssetWriter. Done when both flush + finishWriting() returns.
```

### Key architectural principles

1. **One compositor for preview and export.** Single source of truth for rendered output. No "WYSIWYG drift" between what the user sees and what they get.
2. **Scene graph of `RenderNode`s.** Each feature (background, video, future cursor/zoom/text) is a node. Adding a feature is adding a node type, not rewriting the renderer.
3. **Non-destructive edits.** `Project` is the only mutable state; raw `recording.mov` and audio files are never touched. `edits.json` holds the full editing layer.
4. **Multiple editors coexist.** Each `EditorWindowController` is independent. No shared mutable state between editors.
5. **Compositor is an actor, UI is `@MainActor`.** Metal command encoding happens off-main; UI state changes happen on-main. Standard Swift 6 strict-concurrency boundary.

---

## 4. Components

Grouped by responsibility. Each file has one clear job.

### 4.1 Storage / data

- **`Recording.swift`** — Value type. Fields: `url`, `metadata`, `videoURL`, `micAudioURL?`, `systemAudioURL?`, `cursorURL`, `cursorEvents: [CursorEvent]`. Immutable. Constructed by `BundleReader`.

- **`Project.swift`** — Mutable edit state, `Codable`. Fields:
  ```swift
  struct Project: Codable {
      var trim: TrimRange
      var canvasAspect: CanvasAspect = .ratio16_9   // future-extensible enum
      var background: BackgroundStyle
      var backgroundBlur: Double = 0       // 0…1
      var padding: Double = 0.08           // 0…0.2 (fraction of canvas dimension)
      var cornerRadius: Double = 12        // points
      var shadow: ShadowStyle
      var audio: AudioMix
  }

  enum BackgroundStyle: Codable {
      case wallpaper(id: String)
      case gradient(id: String)
      case color(r: Double, g: Double, b: Double, a: Double)
      case image(bookmarkData: Data)      // security-scoped bookmark to the user's chosen image
      case none
  }

  struct ShadowStyle: Codable {
      var enabled: Bool = true
      var radius: Double = 24            // points
      var opacity: Double = 0.35
  }

  struct AudioMix: Codable {
      var micVolume: Double = 1.0         // 0…1.5
      var micMuted: Bool = false
      var systemVolume: Double = 1.0
      var systemMuted: Bool = false
  }

  struct TrimRange: Codable {
      var inTime: CMTime
      var outTime: CMTime
  }
  ```

- **`BundleReader.swift`** — `func load(_ url: URL) throws -> (Recording, Project)`. Reads `metadata.json`, validates schema_version ≤ 1, verifies `recording.mov` exists and is non-empty, resolves optional audio file URLs based on the metadata's `mic_file_present` / `system_audio_file_present` flags, parses `cursor.jsonl` line-by-line (skipping malformed lines), then reads `edits.json` if present (else returns a default `Project` derived from the recording's duration).

- **`EditsWriter.swift`** — `func save(_ project: Project, to bundleURL: URL) throws`. Atomic write of `edits.json`. Called by `EditorViewModel` after a 1-second debounce on any `Project` mutation, and immediately on window close.

### 4.2 Render layer (Metal)

- **`Compositor.swift`** — Actor. Owns `MTLDevice`, `MTLCommandQueue`, the shader library, and the pipeline states for each render-node type. Public surface:
  ```swift
  actor Compositor {
      func render(_ canvas: Canvas, time: CMTime, viewport: CGSize, into target: any MTLTexture) async
  }
  ```
  Internally walks the canvas's nodes in order, asks each to encode into a single `MTLRenderCommandEncoder`.

- **`Canvas.swift`** — Value type. Ordered `[any RenderNode]`. Built fresh on every relevant Project change via `Canvas.build(from:recording:videoFrame:)`.

- **`RenderNode.swift`** — Protocol.
  ```swift
  protocol RenderNode: Sendable {
      func encode(
          into encoder: MTLRenderCommandEncoder,
          time: CMTime,
          viewport: CGSize,
          resources: RenderResources
      )
  }
  ```

- **`BackgroundNode.swift`** — One of: `.solid(MTLClearColor)`, `.gradient(textureID)`, `.wallpaper(textureID)`, `.image(URL)`. Renders a full-viewport quad sampling the appropriate source. Optional blur pass on the output (gaussian, controlled by `backgroundBlur`).

- **`VideoNode.swift`** — Holds a reference to the current video `CVPixelBuffer` (or nil). On encode: bridges the pixel buffer to a `MTLTexture` via `CVMetalTextureCache`, computes the inset rect based on `padding`, samples the texture with corner-radius SDF in the fragment shader, optionally draws a separate blurred-alpha pass for the drop shadow.

- **`RenderResources.swift`** — Shared GPU resources owned by the Compositor: `CVMetalTextureCache`, default samplers, preset wallpaper/gradient textures (loaded lazily on first reference). Passed by reference to each node's `encode` call.

- **`Shaders.metal`** — Vertex + fragment shaders for background fill, video sampling with corner radius, shadow blur, full-screen passthrough. One file for now; split if it grows past ~200 lines.

### 4.3 Playback / time

- **`PlaybackController.swift`** — `@MainActor ObservableObject`.
  ```swift
  @Published var currentTime: CMTime
  @Published var isPlaying: Bool

  func play()
  func pause()
  func seek(to: CMTime)        // clamps to trim range
  func togglePlay()
  func step(by: CMTime)        // for frame-by-frame stepping
  ```
  When `isPlaying == true`, a `CADisplayLink` advances `currentTime` by actual elapsed wall-clock time per tick. Clamps to `trim.in...trim.out`; auto-pauses on hitting `trim.out`.

- **`VideoFrameSource.swift`** — Actor wrapping `AVAssetReader`. Public:
  ```swift
  actor VideoFrameSource {
      func frame(at: CMTime) async throws -> CVPixelBuffer?
  }
  ```
  Internally maintains an `AVAssetReader` open at the play head's region with a small ring buffer (~30 frames) of decoded pixel buffers. On large seeks (>1s away), tears down the reader and rebuilds at the new time. On small seeks or play-forward, just consumes from the ring buffer.

### 4.4 Preview surface

- **`MetalPreviewView.swift`** — `NSViewRepresentable` for SwiftUI. Wraps a `MetalPreviewNSView` (custom `NSView` hosting a `CAMetalLayer`). The view owns the `CADisplayLink` that drives both `PlaybackController` time advancement and the per-tick render call. Resizes the metal layer on view size change.

### 4.5 Editor UI (SwiftUI)

- **`EditorWindowController.swift`** — `@MainActor` class. Creates an `NSWindow` with `NSHostingController<EditorView>`. Wires up the `EditorViewModel`. Public: `init(recording:, project:)`, `show()`, `close()`. `AppCoordinator` keeps `var openEditors: [EditorWindowController] = []` so multiple editors can be open.

- **`EditorView.swift`** — Root SwiftUI view. 3-row layout: toolbar (title + Export), main content `HStack(MetalPreviewView, InspectorView)`, bottom `VStack(TransportControls, TimelineView)`.

- **`EditorViewModel.swift`** — `@MainActor ObservableObject`. Owns everything (`Recording`, `Project`, `PlaybackController`, `Compositor`, `VideoFrameSource`, `EditsWriter`). Debounces project saves: every mutation to `Project` resets a 1-second timer; on fire, calls `EditsWriter.save`. On `deinit`, flushes immediately.

- **`InspectorView.swift`** — Right panel container. Children: `BackgroundSection`, `ShapeSection`, `AudioSection`. Scrollable vertically.

- **`BackgroundSection.swift`** — Header "Background" + tab bar (`Picker(.segmented)`) with the four tabs. Tab content:
  - **Wallpaper**: `LazyVGrid` of thumbnails from `BackgroundLibrary.wallpapers`. Selected wallpaper has a highlight ring. Click sets `project.background = .wallpaper(id:)`.
  - **Gradient**: same shape, source = `BackgroundLibrary.gradients`. Each thumbnail renders the gradient via a small SwiftUI `LinearGradient`.
  - **Color**: SwiftUI `ColorPicker("Background color", selection: bindingToProjectColor)`. Standard system picker.
  - **Image**: "Choose file…" button → `NSOpenPanel`. Drag-drop also accepted via `.onDrop`. Selected file's security-scoped bookmark stored in `project.background = .image(bookmarkData:)`.

  Below the tabs: "Background blur" slider (`Slider(value: $project.backgroundBlur, in: 0...1)`).

- **`ShapeSection.swift`** — Header "Shape" + three rows:
  - Padding slider (0–0.2) + Reset button
  - Corner radius slider (0–40pt) + Reset button
  - Shadow: toggle + (if enabled) intensity slider (0–1)

- **`AudioSection.swift`** — Header "Audio" + two rows:
  - Mic: speaker icon → click toggles mute, slider (0–1.5) for volume
  - System audio: same
  - Each row only enabled if the corresponding `.m4a` file exists in the bundle.

- **`TimelineView.swift`** — Bottom row. Single horizontal track representing the recording duration. Visual elements:
  - A green/orange band showing the trimmed portion (between trim handles)
  - Two trim handles (small NSView-like grippers) draggable left/right
  - A vertical playhead line at `currentTime`
  - Click on the track jumps the playhead to that position (and pauses if playing)

  Trim handles are clamped: `trim.in ≥ 0`, `trim.out ≤ duration`, `trim.in < trim.out - 1s` (enforce minimum 1-second clip).

- **`TransportControls.swift`** — `⏮ ⏸/▶ ⏭` buttons + a small text label "00:00 / 00:13" for current/duration. Space-bar toggles play.

- **`ExportSheet.swift`** — Modal sheet. Two states:
  - **Idle**: "Export to MP4" form. Resolution dropdown (1080p default), codec (H.264 default, HEVC option), bitrate field. "Save As…" button → `NSSavePanel`.
  - **In progress**: Progress bar with percent, time remaining estimate, current frame number, Cancel button.
  - **Done**: "Reveal in Finder", "Open in QuickTime", "Done" buttons.

### 4.6 Background library

- **`BackgroundLibrary.swift`** — Top-level `enum BackgroundLibrary` with:
  ```swift
  static let wallpapers: [Wallpaper] = [/* 10–12 entries */]
  static let gradients: [Gradient] = [/* 10–12 entries */]
  ```
  Where `Wallpaper { let id: String; let displayName: String; let assetCatalogName: String }` and `Gradient { let id: String; let displayName: String; let stops: [(SIMD4<Float>, Double)]; let angleDegrees: Double }`.

  IDs are stable strings like `"wallpaper.cosmic"` and `"gradient.sunset"` so `Project.background` references survive a code change.

- **`Assets.xcassets/Wallpapers/`** — 10–12 wallpaper images, 1920×1080 PNG. Sourced from royalty-free pools (Unsplash with credit, or Raycast's gradient library which is permissively licensed).

### 4.7 Export pipeline

- **`ExportSettings.swift`** — Value type:
  ```swift
  struct ExportSettings {
      var outputURL: URL
      var resolution: CGSize = CGSize(width: 1920, height: 1080)
      var bitrate: Int = 10_000_000
      var codec: ExportCodec = .h264   // .h264 | .hevc
      var includeAudio: Bool = true
  }
  ```

- **`ExportPipeline.swift`** — Actor.
  ```swift
  actor ExportPipeline {
      func export(
          _ project: Project,
          recording: Recording,
          settings: ExportSettings,
          progress: @Sendable (Double) -> Void
      ) async throws -> URL
  }
  ```
  Sets up an `AVAssetWriter` at `settings.outputURL` with one video input and one audio input. Spawns two child Tasks:
  - **Video task**: iterates `t = trim.in` to `trim.out` stepping by `1/fps`. For each `t`, asks `VideoFrameSource` for a frame, builds a `Canvas`, renders via `Compositor` into a `CVPixelBuffer` from a `CVPixelBufferPool` (matching settings.resolution), appends to the video input via the pixel buffer adaptor.
  - **Audio task**: runs `AudioExportMixer` over the trim range and appends mixed PCM samples to the audio input.

  Both check `Task.isCancelled` between buffers. On cancellation, calls `assetWriter.cancelWriting()` and deletes the partial output. On error, deletes the partial output and rethrows.

- **`AudioExportMixer.swift`** — Mixes `mic.m4a` + `system.m4a` with the `Project.audio` volumes via `AVAudioEngine` offline-render mode. Output: AAC samples at the export's audio rate (48 kHz stereo). If only one audio source exists, pans it to stereo and runs through the same path.

### 4.8 AppCoordinator integration

Modify `ClockWerk/UI/AppCoordinator.swift`:

```swift
// At end of stopRequested(), after writer.finalize:
do {
    let (recording, project) = try BundleReader.load(bundleURL)
    let editor = EditorWindowController(recording: recording, project: project)
    editor.show()
    openEditors.append(editor)
} catch {
    Self.logger.error("could not open editor for new bundle: \(error)")
    lastError = "Couldn't open editor: \(error.localizedDescription)"
}
```

`openEditors: [EditorWindowController]` is a new property. Editors remove themselves from the array on window close (via a weak callback set on the controller).

---

## 5. Data flow

### 5.1 Open-editor-on-stop

```
AppCoordinator.stopRequested()
  → session.stop()
  → writer.finalize(durationMs:)            // .clockwerk bundle sealed
  → BundleReader.load(bundleURL)
      → reads metadata.json, cursor.jsonl
      → resolves recording.mov + audio URLs
      → returns (Recording, Project) — Project is default since edits.json absent
  → EditorWindowController(recording:, project:)
  → controller.show() — NSWindow appears, editor loads
```

### 5.2 Editor steady-state

```
EditorViewModel holds: Recording (immutable), Project (mutable, @Published),
  PlaybackController, Compositor, VideoFrameSource.

User edits Project field (e.g., Padding slider):
  Project.padding = 0.12
  → @Published fires, InspectorView re-renders slider
  → Canvas is rebuilt on next render (cheap; node value types)
  → Next CADisplayLink tick uses the new Canvas → preview updates within one frame
  → EditsWriter debounce timer reset (1s)
  → On timer fire: EditsWriter.save(project, to: bundle.url) writes edits.json atomically
```

### 5.3 Preview frame render (60 Hz)

```
CADisplayLink tick on main:
  → currentTime = PlaybackController.currentTime
  → frame = await VideoFrameSource.frame(at: currentTime)
  → canvas = Canvas.build(from: project, recording: recording, videoFrame: frame)
  → drawable = metalLayer.nextDrawable()
  → await Compositor.render(canvas, time: currentTime, viewport: layer.drawableSize, into: drawable.texture)
  → drawable.present()
```

### 5.4 Playback timing

`PlaybackController` advances `currentTime` by the actual elapsed wall time per `CADisplayLink` tick when playing. Clamps to `trim.in...trim.out`. Auto-pauses on hitting `trim.out`. Scrub via `TimelineView` directly sets `currentTime`.

### 5.5 Trim

`TrimRange { in: CMTime, out: CMTime }` lives in `Project`. Both `PlaybackController` (clamps current time) and `ExportPipeline` (iterates only the trimmed range) consume the same range. The video file is never touched.

### 5.6 Export

```
User clicks Export:
  → ExportSheet appears (Idle state)
  → user picks output URL + advanced settings → clicks Save
  → ExportSheet switches to In Progress
  → Task spawned: try await ExportPipeline.export(project, recording, settings:, progress: { p in
      sheet.progress = p
    })

ExportPipeline:
  → setup AVAssetWriter at output URL with video + audio inputs
  → spawn two concurrent Tasks (video render, audio mix)
  → await both → finishWriting
  → on success, sheet → Done state ("Reveal in Finder" / "Open" / "Done")
  → on cancel or error, sheet → error message, partial file deleted

Renders fully offline (faster than realtime).
```

### 5.7 Scene graph construction

```swift
extension Canvas {
    static func build(from project: Project, recording: Recording, videoFrame: CVPixelBuffer?) -> Canvas {
        var nodes: [any RenderNode] = []
        nodes.append(BackgroundNode(style: project.background, blur: project.backgroundBlur))
        nodes.append(VideoNode(
            frame: videoFrame,
            padding: project.padding,
            cornerRadius: project.cornerRadius,
            shadow: project.shadow,
            sourceAspect: Double(recording.metadata.video.width) / Double(recording.metadata.video.height)
        ))
        return Canvas(nodes: nodes)
    }
}
```

Rebuilding the Canvas every frame is cheap (just value-type construction). The actual GPU work is what costs — and that's necessarily per-frame.

### 5.8 Persistence

```
Any @Published change to Project
  → EditorViewModel debounces 1s
  → on fire: EditsWriter.save(project, to: bundle.url) → edits.json (atomic)

On editor window close: flush immediately (no debounce wait).

On bundle re-open via AppCoordinator (or future Recents click):
  → BundleReader.load reads edits.json if present → restored Project
  → else default Project from recording duration
```

### 5.9 Preview vs. export resolution

- **Preview** renders at the on-screen size of the canvas view (whatever the user resized the editor window to). Faster, lower GPU cost.
- **Export** renders at `settings.resolution` (default 1920×1080), independent of preview size.

Both use the same Compositor. Same scene graph. Output is pixel-identical at matched resolutions; the preview is a downscaled version of what the export would produce.

---

## 6. Error handling

### 6.1 Error classes

| Class | Examples | Strategy |
|---|---|---|
| **Bundle invalid** | `metadata.json` missing, `schema_version > 1`, `recording.mov` 0-byte | Refuse to open. `NSAlert`: "This recording is corrupt or from a newer ClockWerk version." Offer Reveal in Finder + Delete. No editor opens. |
| **edits.json corrupt** | JSON parse fails, fields unrecognized | Log + recover with default `Project`. Rename old file to `edits.json.bad`. Editor opens normally. |
| **Video decode error** | `AVAssetReader` glitches mid-stream | `VideoFrameSource` returns last good frame. `VideoNode` continues. Single-frame visual glitch worst case. |
| **Metal device lost** | OS reports GPU reset / eGPU disconnect | Stop the `CADisplayLink`. Banner over preview: "Graphics error — reopen the editor." Don't crash. |
| **Export disk full** | `AVAssetWriter` returns disk error mid-write | Cancel both tasks. Delete partial output. `ExportSheet` shows specific error with frame/percent context. |
| **Export codec error** | A frame rejected by encoder | Same as disk full. (We learned this lesson the hard way in Phase 1.) |
| **User cancels export** | Cancel button | Both Tasks check `Task.isCancelled` between frames/buffers. `assetWriter.cancelWriting()` then delete partial output. Sheet closes. |
| **Image bookmark unresolvable** | User moved/deleted the background image after picking it | Fall back to solid color black. Log warning. Editor still works. |

### 6.2 Logging

`os.Logger` with subsystem `com.shobhit.clockwerk` and four new categories:
- `editor` — editor open/close, save events
- `compositor` — Metal device init, pipeline create, render errors
- `playback` — play/pause/seek transitions
- `export` — export start, progress milestones, success/fail

### 6.3 User-facing error surface

- Bundle-load failures: blocking `NSAlert` (rare; the user did something specific to trigger).
- Edits-save failures (e.g., disk full while typing): non-modal banner at top of editor: "Changes can't be saved (disk full)". In-memory state continues to work.
- Export failures: detailed message in the `ExportSheet` including frame/percent context. No retry button in Phase 2; user closes and tries again.

### 6.4 Diagnostic context

Export failures embed the frame number, percent complete, and underlying error string in both the user-facing message and the log. Phase 1 taught us that "An unknown error occurred (-12345)" is useless without context.

---

## 7. Testing

### 7.1 Layer 1 — Unit tests (XCTest; fast; every commit)

- `Project` Codable round-trip; all `BackgroundStyle` cases; forward-compat (extra fields ignored, missing fields defaulted)
- `BundleReader` happy path against a fixture bundle
- `BundleReader` failure modes: missing metadata.json, schema version too new, missing recording.mov, 0-byte recording.mov, corrupt cursor.jsonl
- `EditsWriter` round-trip
- `PlaybackController` state machine: play, pause, seek, step. Trim clamping. Auto-pause at out.
- `TrimRange` validation: in < out, both within duration, minimum 1s clip
- `BackgroundLibrary` — all wallpaper ids resolve to real asset names; all gradient ids resolve to definitions; no duplicate ids
- `AudioMix` clamping (0…1.5)

Coverage target: 80%+ on `Project`, `BundleReader`, `EditsWriter`, `PlaybackController`, `TrimRange`.

### 7.2 Layer 2 — Scene-graph construction tests (XCTest; no GPU)

Test the `Canvas.build(from:recording:videoFrame:)` function purely as a value-type construction. No Metal needed.

- Given a `Project` with each `BackgroundStyle` case, the constructed `Canvas` has the expected `BackgroundNode` configuration (style param matches)
- Padding / corner radius / shadow values propagate from `Project` to `VideoNode`
- Node ordering: `BackgroundNode` always first, `VideoNode` always second
- `videoFrame: nil` produces a `VideoNode` whose `frame` is nil (renders nothing at GPU time, but the node exists)

### 7.3 Layer 3 — Render-output integration tests (XCTest; slow; not on every commit)

- Reference render: canonical scene → MTLTexture → readback → compare to checked-in golden PNG (per-channel tolerance ≤ 2/255)
- All preset wallpapers/gradients render without Metal validation errors
- Shadow shader: alpha falls off smoothly outside the video rect
- Corner radius shader: alpha 1 at center, 0 outside rounded rect, smooth at corners

Reference PNGs are golden files. Failure means either fix the shader or update the golden after visual review.

### 7.4 Layer 4 — Export integration tests (XCTest; slowest)

- End-to-end export of a 1-second fixture bundle: asserts MP4 has expected tracks, duration ± 1 frame, plays via `AVAsset` introspection
- Audio mix correctness: 1kHz tone mic + silence system @ 50/50 → exported audio FFT'd; expect 1kHz peak at expected amplitude
- Export cancel: start, cancel after 100ms, assert both Tasks return, no partial file, elapsed < 500ms
- Export disk-full simulation: tmpfs-backed output, assert writer error reported + partial deleted

### 7.5 Layer 5 — Manual QA (per-release checklist)

- Record → editor opens → trim → adjust padding → export → resulting MP4 plays cleanly in QuickTime + VLC + Finder QuickLook
- All preset backgrounds render correctly in preview AND export (WYSIWYG check)
- Image upload: drag-drop and Choose File both work; image survives bundle reopen
- Multiple editor windows open simultaneously; closing one doesn't affect the others
- Export progress UI accurate (±20%)
- Cancel during long export cleans up properly
- Reopen a bundle with existing `edits.json` restores exact state

### 7.6 What we don't test in Phase 2

- Perceptual shader quality (subjective; reference PNG renders are the proxy)
- Performance benchmarks (Phase 9 polish)
- Memory pressure during long edits (separate stress test)

### 7.7 Test seams

Two protocol abstractions for testability:

- **`VideoFrameProviding`** — wraps `VideoFrameSource`; real + fake. Lets editor unit tests run without a real `.mov` file.
- **`PlaybackClock`** — wraps `CADisplayLink`; real + `ManualPlaybackClock` for time-advancement tests.

The Metal compositor is **not** wrapped behind a protocol — rendering correctness is validated by Layer 3 reference-PNG tests instead. The Compositor itself takes an `MTLDevice` in its initializer so tests that need a real Metal pipeline can pass one in (any modern Mac has a usable system default device).

`AVAssetWriter`, `AVAssetReader`, `AVAudioEngine`, etc. are not wrapped; their behavior is validated by Layer 4 integration tests.

---

## 8. Risks and open questions

### 8.1 Known risks

| Risk | Likelihood | Impact | Mitigation |
|---|---|---|---|
| Metal shader complexity bites us | Medium | Medium | Reference-PNG tests catch regressions; start with the simplest possible shaders and grow |
| `AVAssetReader` ring buffer adds complexity | Medium | Low | Start without the ring buffer (per-seek decode); add only if scrubbing is too slow |
| Audio mixer offline render via AVAudioEngine has quirks | Medium | Medium | Have a fallback path: if offline-render fails, fall back to "use mic only" or "use system only" rather than crashing the export |
| Drop shadow blur performance at 4K | Low | Medium | Reduce shadow blur radius automatically at higher resolutions; or do shadow in a downsampled pass |
| Preset wallpapers / gradients legal sourcing | Medium | Low | Use Raycast Wallpapers + permissive Unsplash subset; document credit in About panel |

### 8.2 Open questions (resolvable during implementation)

- Default value for `padding`: 0.08 (8% of canvas) feels right for a 1920×1080 canvas. Validate during integration.
- Default value for `cornerRadius`: 12pt. Maybe should scale with canvas size — defer to QA feedback.
- Audio export bitrate: 192 kbps stereo AAC reasonable for screen recordings.
- Whether to debounce edits-save by 1s or 500ms or 2s — settle by feel during QA.
- Editor window default size and position — center on screen at 80% of available space.

---

## 9. Out of scope (explicit reminders)

Anything below is **not** part of Phase 2 and **must not** be added during Phase 2 implementation without re-opening this spec:

- Cursor rendering from `cursor.jsonl`
- Zoom blocks (auto / manual / instant)
- Webcam overlay
- Audio processing (noise removal, normalize, ducking)
- Captions / on-device transcription
- Text annotations
- Masking / spotlight
- Device frames (iPhone / Mac frames around the video)
- Multi-segment / razor editing
- Vertical / square / custom-aspect export
- Custom gradient editor
- Preset library across recordings
- Background video / blur-of-captured-frame background / transparent background
- Recents UI library upgrade (grid, search, etc.)
- Menu bar item, app icon, code signing, distribution
- GIF / WebM / ProRes export
- Per-app audio capture or any change to the capture engine

---
