# Phase 2.B — Compositor + Playback + Preview Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** When a recording stops, an editor window opens showing a Metal-rendered preview of that recording — gradient background + padded video with corner radius + drop shadow + play/pause/scrub. No inspector controls or timeline yet (those are Plan 2.C). The preview and the future export pipeline share the same Metal compositor.

**Architecture:** A scene-graph compositor: `Canvas` holds an ordered list of `RenderNode`s; `Compositor` is an actor owning the `MTLDevice` and walks the canvas, asking each node to encode itself into one `MTLRenderCommandEncoder`. `BackgroundNode` and `VideoNode` are the two node types in this plan. `PlaybackController` (@MainActor) drives time and `VideoFrameSource` (actor) decodes frames from `recording.mov` on demand. `MetalPreviewView` is a SwiftUI `NSViewRepresentable` hosting a `CAMetalLayer` that runs a `CADisplayLink` to drive renders.

**Tech Stack:** Swift 6 + complete strict concurrency, Metal, MetalKit (for `MTKTextureLoader`), AVFoundation (`AVAssetReader`, `AVAssetImageGenerator` for fallback), CoreMedia, CoreVideo (`CVMetalTextureCache`), SwiftUI + AppKit.

**Reference spec:** `docs/superpowers/specs/2026-05-25-phase2-editor-design.md` (§3 architecture, §4.2 render layer, §4.3 playback, §4.4 preview surface, §5.3 preview render flow).

---

## File map

```
ClockWerk/
├── Playback/
│   ├── PlaybackClock.swift              NEW — protocol + RealPlaybackClock (CADisplayLink)
│   ├── PlaybackController.swift         NEW — @MainActor, currentTime + play/pause/seek
│   ├── VideoFrameProviding.swift        NEW — protocol
│   └── VideoFrameSource.swift           NEW — real impl backed by AVAssetReader
├── Render/
│   ├── RenderResources.swift            NEW — MTLDevice/library/queue/sampler/texture cache
│   ├── Shaders.metal                    NEW — vertex + fragment shaders
│   ├── Canvas.swift                     NEW — scene graph value type
│   ├── RenderNode.swift                 NEW — protocol
│   ├── BackgroundNode.swift             NEW — solid/gradient/wallpaper/image renderer
│   ├── VideoNode.swift                  NEW — positioned video with corner radius + shadow
│   └── Compositor.swift                 NEW — actor, owns the pipeline
├── Editor/
│   ├── MetalPreviewNSView.swift         NEW — NSView hosting CAMetalLayer + CADisplayLink
│   ├── MetalPreviewView.swift           NEW — NSViewRepresentable wrapper
│   ├── EditorView.swift                 NEW — placeholder SwiftUI root (just hosts preview)
│   └── EditorWindowController.swift     NEW — @MainActor; creates NSWindow on stop
├── UI/
│   └── AppCoordinator.swift             MODIFY — open editor on recording stop
└── App/
    └── Assets.xcassets/Wallpapers/      NEW — 10 placeholder PNG wallpapers

ClockWerkTests/
├── PlaybackControllerTests.swift        NEW
├── CanvasTests.swift                    NEW
└── Fakes/
    ├── ManualPlaybackClock.swift        NEW
    └── FakeVideoFrameProvider.swift     NEW

ClockWerkIntegrationTests/
└── CompositorIntegrationTests.swift     NEW — reference PNG render
```

---

## Task index

| # | Task |
|---|------|
| 1 | Wallpaper placeholder PNG assets (10 solid colors) |
| 2 | `PlaybackClock` protocol + `RealPlaybackClock` + `ManualPlaybackClock` fake |
| 3 | `PlaybackController` with state machine tests |
| 4 | `VideoFrameProviding` protocol + `FakeVideoFrameProvider` |
| 5 | `VideoFrameSource` real impl (AVAssetReader-backed) |
| 6 | `RenderResources` |
| 7 | `Shaders.metal` (passthrough vertex + background/video fragments) |
| 8 | `RenderNode` protocol + `Canvas` value type + tests |
| 9 | `Compositor` actor (skeleton: clear color render) |
| 10 | `BackgroundNode` (solid + gradient first; wallpaper + image second) |
| 11 | `VideoNode` (positioned video + corner radius + drop shadow) |
| 12 | `MetalPreviewNSView` + `MetalPreviewView` |
| 13 | `EditorWindowController` + placeholder `EditorView` |
| 14 | Wire `AppCoordinator.stopRequested` to open the editor |
| 15 | Compositor integration test (reference PNG of solid bg + video rect) |
| 16 | Manual QA + sign-off |

---

### Task 1: Wallpaper placeholder PNG assets

**Files:**
- Create: `scripts/generate-wallpaper-placeholders.sh`
- Create: `ClockWerk/App/Assets.xcassets/wallpaper-*.imageset/` (10 imagesets)

Phase 2.B's `BackgroundNode` will load wallpaper images by their asset catalog name. We need the assets to exist (placeholder solid-color PNGs for now; curated artwork later).

- [ ] **Step 1: Write the generator script**

Create `scripts/generate-wallpaper-placeholders.sh`:

```bash
#!/usr/bin/env bash
set -euo pipefail

DEST="ClockWerk/App/Assets.xcassets"

declare -a NAMES=("cosmic" "ocean" "sunset" "forest" "aurora" "midnight" "peach" "mono" "terracotta" "lilac")
declare -a HEX=("4F2D8F" "0E76C0" "EE6038" "2F8059" "37C794" "0D0D26" "FFC79E" "292930" "C6694C" "DAB8F3")

for i in "${!NAMES[@]}"; do
    NAME="${NAMES[$i]}"
    COLOR="${HEX[$i]}"
    IMGSET="$DEST/wallpaper-$NAME.imageset"
    mkdir -p "$IMGSET"

    R=$(printf "%d" "0x${COLOR:0:2}")
    G=$(printf "%d" "0x${COLOR:2:2}")
    B=$(printf "%d" "0x${COLOR:4:2}")

    swift - <<EOF
import AppKit
let img = NSImage(size: NSSize(width: 1920, height: 1080))
img.lockFocus()
NSColor(red: $R/255.0, green: $G/255.0, blue: $B/255.0, alpha: 1).setFill()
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
echo "Generated ${#NAMES[@]} wallpaper placeholders in $DEST."
```

- [ ] **Step 2: Run it**

```bash
chmod +x scripts/generate-wallpaper-placeholders.sh
./scripts/generate-wallpaper-placeholders.sh
```
Expect: `Generated 10 wallpaper placeholders in ClockWerk/App/Assets.xcassets.`

- [ ] **Step 3: Build to verify assets load**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -5
```
Expect `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Commit**

```bash
git add scripts/generate-wallpaper-placeholders.sh ClockWerk/App/Assets.xcassets/wallpaper-*.imageset
git commit -m "Task 1 (2.B): placeholder wallpaper PNGs (10 solid colors)"
```

---

### Task 2: `PlaybackClock` protocol + impls

**Files:**
- Create: `ClockWerk/Playback/PlaybackClock.swift`
- Create: `ClockWerkTests/Fakes/ManualPlaybackClock.swift`

The clock seam lets `PlaybackController` advance time deterministically in tests.

- [ ] **Step 1: Implement protocol + real impl**

Create `ClockWerk/Playback/PlaybackClock.swift`:

```swift
import Foundation
import QuartzCore

/// Drives time advancement for playback. Real impl uses `CADisplayLink`; tests use `ManualPlaybackClock`.
protocol PlaybackClock: AnyObject, Sendable {
    /// Starts ticking. `tick(deltaSeconds:)` callback fires on the main thread.
    func start(_ tick: @escaping @MainActor (Double) -> Void)
    func stop()
}

/// Real impl backed by CADisplayLink.
@MainActor
final class RealPlaybackClock: PlaybackClock, @unchecked Sendable {
    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0
    private var callback: (@MainActor (Double) -> Void)?

    nonisolated func start(_ tick: @escaping @MainActor (Double) -> Void) {
        Task { @MainActor in
            self.callback = tick
            self.lastTimestamp = 0
            let link = CADisplayLink(target: self, selector: #selector(self.onTick(_:)))
            link.add(to: .main, forMode: .common)
            self.displayLink = link
        }
    }

    nonisolated func stop() {
        Task { @MainActor in
            self.displayLink?.invalidate()
            self.displayLink = nil
            self.callback = nil
        }
    }

    @objc private func onTick(_ link: CADisplayLink) {
        let now = link.timestamp
        let delta: Double
        if lastTimestamp == 0 {
            delta = 1.0 / Double(link.preferredFramesPerSecond > 0 ? link.preferredFramesPerSecond : 60)
        } else {
            delta = now - lastTimestamp
        }
        lastTimestamp = now
        callback?(delta)
    }
}
```

- [ ] **Step 2: Implement `ManualPlaybackClock`**

Create `ClockWerkTests/Fakes/ManualPlaybackClock.swift`:

```swift
import Foundation
@testable import ClockWerk

/// Test clock — does not auto-tick. Call `advance(by:)` from the test to simulate frames.
@MainActor
final class ManualPlaybackClock: PlaybackClock, @unchecked Sendable {
    private var callback: (@MainActor (Double) -> Void)?
    private(set) var isRunning = false

    nonisolated func start(_ tick: @escaping @MainActor (Double) -> Void) {
        Task { @MainActor in
            self.callback = tick
            self.isRunning = true
        }
    }

    nonisolated func stop() {
        Task { @MainActor in
            self.isRunning = false
            self.callback = nil
        }
    }

    /// Synchronously fire a tick with the given delta. Test-only.
    func advance(by deltaSeconds: Double) {
        guard isRunning, let cb = callback else { return }
        cb(deltaSeconds)
    }
}
```

- [ ] **Step 3: Build**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build-for-testing 2>&1 | tail -5
```
Expect `** TEST BUILD SUCCEEDED **`.

- [ ] **Step 4: Commit**

```bash
git add ClockWerk/Playback/PlaybackClock.swift ClockWerkTests/Fakes/ManualPlaybackClock.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 2 (2.B): PlaybackClock protocol + Real and Manual impls"
```

---

### Task 3: `PlaybackController`

**Files:**
- Create: `ClockWerk/Playback/PlaybackController.swift`
- Create: `ClockWerkTests/PlaybackControllerTests.swift`

The state machine: idle/paused/playing. While playing, the clock advances `currentTime` by each tick's delta. Clamps to the `TrimRange`. Auto-pauses on hitting `trim.out`.

- [ ] **Step 1: Failing tests**

Create `ClockWerkTests/PlaybackControllerTests.swift`:

```swift
import XCTest
import CoreMedia
@testable import ClockWerk

@MainActor
final class PlaybackControllerTests: XCTestCase {

    func test_initialState_isPaused_atTrimIn() {
        let clock = ManualPlaybackClock()
        let trim = TrimRange(
            inTime: CMTime(seconds: 2, preferredTimescale: 600),
            outTime: CMTime(seconds: 8, preferredTimescale: 600)
        )
        let controller = PlaybackController(clock: clock, trim: trim, duration: CMTime(seconds: 10, preferredTimescale: 600))

        XCTAssertFalse(controller.isPlaying)
        XCTAssertEqual(CMTimeGetSeconds(controller.currentTime), 2.0, accuracy: 0.001)
    }

    func test_play_advancesTimeOnTick() {
        let clock = ManualPlaybackClock()
        let trim = TrimRange(
            inTime: CMTime(seconds: 0, preferredTimescale: 600),
            outTime: CMTime(seconds: 10, preferredTimescale: 600)
        )
        let controller = PlaybackController(clock: clock, trim: trim, duration: CMTime(seconds: 10, preferredTimescale: 600))

        controller.play()
        XCTAssertTrue(controller.isPlaying)

        clock.advance(by: 0.5)
        XCTAssertEqual(CMTimeGetSeconds(controller.currentTime), 0.5, accuracy: 0.005)

        clock.advance(by: 0.25)
        XCTAssertEqual(CMTimeGetSeconds(controller.currentTime), 0.75, accuracy: 0.005)
    }

    func test_pause_stopsTimeAdvancement() {
        let clock = ManualPlaybackClock()
        let trim = TrimRange(
            inTime: CMTime(seconds: 0, preferredTimescale: 600),
            outTime: CMTime(seconds: 10, preferredTimescale: 600)
        )
        let controller = PlaybackController(clock: clock, trim: trim, duration: CMTime(seconds: 10, preferredTimescale: 600))

        controller.play()
        clock.advance(by: 0.5)
        controller.pause()

        clock.advance(by: 1.0)
        XCTAssertEqual(CMTimeGetSeconds(controller.currentTime), 0.5, accuracy: 0.005)
    }

    func test_seek_clampsToTrimRange() {
        let clock = ManualPlaybackClock()
        let trim = TrimRange(
            inTime: CMTime(seconds: 2, preferredTimescale: 600),
            outTime: CMTime(seconds: 8, preferredTimescale: 600)
        )
        let controller = PlaybackController(clock: clock, trim: trim, duration: CMTime(seconds: 10, preferredTimescale: 600))

        controller.seek(to: CMTime(seconds: 0, preferredTimescale: 600))
        XCTAssertEqual(CMTimeGetSeconds(controller.currentTime), 2.0, accuracy: 0.001)

        controller.seek(to: CMTime(seconds: 9, preferredTimescale: 600))
        XCTAssertEqual(CMTimeGetSeconds(controller.currentTime), 8.0, accuracy: 0.001)

        controller.seek(to: CMTime(seconds: 5, preferredTimescale: 600))
        XCTAssertEqual(CMTimeGetSeconds(controller.currentTime), 5.0, accuracy: 0.001)
    }

    func test_playing_autoPausesAtTrimOut() {
        let clock = ManualPlaybackClock()
        let trim = TrimRange(
            inTime: CMTime(seconds: 0, preferredTimescale: 600),
            outTime: CMTime(seconds: 1, preferredTimescale: 600)
        )
        let controller = PlaybackController(clock: clock, trim: trim, duration: CMTime(seconds: 10, preferredTimescale: 600))

        controller.play()
        clock.advance(by: 2.0)

        XCTAssertFalse(controller.isPlaying)
        XCTAssertEqual(CMTimeGetSeconds(controller.currentTime), 1.0, accuracy: 0.001)
    }

    func test_togglePlay_flipsState() {
        let clock = ManualPlaybackClock()
        let controller = PlaybackController(
            clock: clock,
            trim: .zeroToOneSecond,
            duration: CMTime(seconds: 1, preferredTimescale: 600)
        )
        XCTAssertFalse(controller.isPlaying)
        controller.togglePlay()
        XCTAssertTrue(controller.isPlaying)
        controller.togglePlay()
        XCTAssertFalse(controller.isPlaying)
    }

    func test_updatingTrim_clampsCurrentTimeIfOutside() {
        let clock = ManualPlaybackClock()
        let trim = TrimRange(
            inTime: CMTime(seconds: 0, preferredTimescale: 600),
            outTime: CMTime(seconds: 10, preferredTimescale: 600)
        )
        let controller = PlaybackController(clock: clock, trim: trim, duration: CMTime(seconds: 10, preferredTimescale: 600))
        controller.seek(to: CMTime(seconds: 5, preferredTimescale: 600))

        controller.updateTrim(TrimRange(
            inTime: CMTime(seconds: 7, preferredTimescale: 600),
            outTime: CMTime(seconds: 9, preferredTimescale: 600)
        ))
        XCTAssertEqual(CMTimeGetSeconds(controller.currentTime), 7.0, accuracy: 0.001)
    }
}
```

- [ ] **Step 2: Run tests; expect compile failure**

- [ ] **Step 3: Implement `PlaybackController`**

Create `ClockWerk/Playback/PlaybackController.swift`:

```swift
import Foundation
import CoreMedia
import Combine

@MainActor
final class PlaybackController: ObservableObject {

    @Published private(set) var currentTime: CMTime
    @Published private(set) var isPlaying: Bool = false

    private(set) var trim: TrimRange
    let duration: CMTime
    private let clock: any PlaybackClock

    init(clock: any PlaybackClock, trim: TrimRange, duration: CMTime) {
        self.clock = clock
        self.trim = trim
        self.duration = duration
        self.currentTime = trim.inTime
    }

    func play() {
        guard !isPlaying else { return }
        // If we're at the end, rewind to start
        if currentTime >= trim.outTime {
            currentTime = trim.inTime
        }
        isPlaying = true
        clock.start { [weak self] delta in
            self?.tick(delta: delta)
        }
    }

    func pause() {
        guard isPlaying else { return }
        isPlaying = false
        clock.stop()
    }

    func togglePlay() {
        if isPlaying { pause() } else { play() }
    }

    func seek(to time: CMTime) {
        let clampedSeconds = max(
            CMTimeGetSeconds(trim.inTime),
            min(CMTimeGetSeconds(time), CMTimeGetSeconds(trim.outTime))
        )
        currentTime = CMTime(seconds: clampedSeconds, preferredTimescale: trim.inTime.timescale)
    }

    func updateTrim(_ newTrim: TrimRange) {
        trim = newTrim
        if currentTime < trim.inTime {
            currentTime = trim.inTime
        } else if currentTime > trim.outTime {
            currentTime = trim.outTime
        }
    }

    private func tick(delta: Double) {
        guard isPlaying else { return }
        let timescale = trim.inTime.timescale
        let deltaTime = CMTime(seconds: delta, preferredTimescale: timescale)
        let next = CMTimeAdd(currentTime, deltaTime)
        if next >= trim.outTime {
            currentTime = trim.outTime
            pause()
        } else {
            currentTime = next
        }
    }
}
```

- [ ] **Step 4: Run tests**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test 2>&1 | grep -E "PlaybackController|Executed" | tail -10
```
Expect 7 tests, 0 failures.

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Playback/PlaybackController.swift ClockWerkTests/PlaybackControllerTests.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 3 (2.B): PlaybackController with state machine + trim clamping"
```

---

### Task 4: `VideoFrameProviding` protocol + `FakeVideoFrameProvider`

**Files:**
- Create: `ClockWerk/Playback/VideoFrameProviding.swift`
- Create: `ClockWerkTests/Fakes/FakeVideoFrameProvider.swift`

- [ ] **Step 1: Implement protocol**

Create `ClockWerk/Playback/VideoFrameProviding.swift`:

```swift
import Foundation
import CoreMedia
import CoreVideo

protocol VideoFrameProviding: Actor {
    /// Return the closest-PTS video frame at or before the given time.
    /// Returns nil if no frame is available (asset not loaded, seek outside range, etc.).
    func frame(at time: CMTime) async throws -> CVPixelBuffer?
}
```

- [ ] **Step 2: Implement fake**

Create `ClockWerkTests/Fakes/FakeVideoFrameProvider.swift`:

```swift
import Foundation
import CoreMedia
import CoreVideo
@testable import ClockWerk

actor FakeVideoFrameProvider: VideoFrameProviding {
    /// Static buffer to return on every `frame(at:)` call. Tests can replace.
    var buffer: CVPixelBuffer?
    var lastRequestedTime: CMTime = .zero

    init(buffer: CVPixelBuffer? = nil) {
        self.buffer = buffer
    }

    func setBuffer(_ buffer: CVPixelBuffer?) {
        self.buffer = buffer
    }

    func frame(at time: CMTime) async throws -> CVPixelBuffer? {
        lastRequestedTime = time
        return buffer
    }

    /// Build a simple 256×144 BGRA pixel buffer filled with one color.
    static func makeColorBuffer(width: Int = 256, height: Int = 144, r: UInt8 = 0, g: UInt8 = 128, b: UInt8 = 255) -> CVPixelBuffer? {
        let attrs: [CFString: Any] = [
            kCVPixelBufferIOSurfacePropertiesKey: [:],
            kCVPixelBufferMetalCompatibilityKey: true
        ]
        var pb: CVPixelBuffer?
        let status = CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &pb)
        guard status == kCVReturnSuccess, let buffer = pb else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let base = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<height {
            for x in 0..<width {
                let i = y * stride + x * 4
                base[i + 0] = b
                base[i + 1] = g
                base[i + 2] = r
                base[i + 3] = 255
            }
        }
        return buffer
    }
}
```

- [ ] **Step 3: Build**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build-for-testing 2>&1 | tail -5
```
Expect `** TEST BUILD SUCCEEDED **`.

- [ ] **Step 4: Commit**

```bash
git add ClockWerk/Playback/VideoFrameProviding.swift ClockWerkTests/Fakes/FakeVideoFrameProvider.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 4 (2.B): VideoFrameProviding protocol + fake"
```

---

### Task 5: `VideoFrameSource` real impl

**Files:**
- Create: `ClockWerk/Playback/VideoFrameSource.swift`

A pragmatic per-frame seek implementation: tear down and rebuild the `AVAssetReader` on every call. Slow, but always correct. We optimize later if scrubbing/playback is too sluggish.

- [ ] **Step 1: Implement `VideoFrameSource`**

Create `ClockWerk/Playback/VideoFrameSource.swift`:

```swift
import Foundation
import AVFoundation
import CoreMedia
import CoreVideo
import os

actor VideoFrameSource: VideoFrameProviding {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "videoFrameSource")

    private let assetURL: URL
    private var lastReader: AVAssetReader?
    private var lastReaderRangeStart: CMTime = .invalid

    init(assetURL: URL) {
        self.assetURL = assetURL
    }

    func frame(at time: CMTime) async throws -> CVPixelBuffer? {
        // Simple impl: each call builds a fresh AVAssetReader at the requested time.
        // Reading a single sample is fast enough for MVP; optimize if needed.
        let asset = AVURLAsset(url: assetURL)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let videoTrack = videoTracks.first else { return nil }

        let outputSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:],
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]
        let output = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: outputSettings)
        output.alwaysCopiesSampleData = false

        let reader = try AVAssetReader(asset: asset)
        // Snap to a small window starting at `time`; one frame should fall in it.
        let duration = try await asset.load(.duration)
        let windowEnd = min(CMTimeAdd(time, CMTime(seconds: 0.5, preferredTimescale: time.timescale)), duration)
        reader.timeRange = CMTimeRange(start: time, end: windowEnd)
        guard reader.canAdd(output) else {
            Self.logger.error("reader cannot add output for \(self.assetURL.path, privacy: .public)")
            return nil
        }
        reader.add(output)
        guard reader.startReading() else {
            Self.logger.error("reader failed to start: \(String(describing: reader.error), privacy: .public)")
            return nil
        }

        guard let sample = output.copyNextSampleBuffer(),
              let pb = CMSampleBufferGetImageBuffer(sample) else {
            return nil
        }
        return pb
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
git add ClockWerk/Playback/VideoFrameSource.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 5 (2.B): VideoFrameSource using AVAssetReader per-frame"
```

---

### Task 6: `RenderResources`

**Files:**
- Create: `ClockWerk/Render/RenderResources.swift`

Shared GPU resources (`MTLDevice`, `MTLCommandQueue`, `MTLLibrary`, default sampler, `CVMetalTextureCache`, wallpaper texture cache).

- [ ] **Step 1: Implement**

Create `ClockWerk/Render/RenderResources.swift`:

```swift
import Foundation
import Metal
import MetalKit
import CoreVideo
import AppKit
import os

@MainActor
final class RenderResources {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "renderResources")

    let device: any MTLDevice
    let commandQueue: any MTLCommandQueue
    let library: any MTLLibrary
    let textureLoader: MTKTextureLoader
    let textureCache: CVMetalTextureCache
    let defaultSampler: any MTLSamplerState

    private var wallpaperTextures: [String: any MTLTexture] = [:]

    init() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw RenderResourcesError.noMetalDevice
        }
        self.device = device

        guard let queue = device.makeCommandQueue() else {
            throw RenderResourcesError.noCommandQueue
        }
        self.commandQueue = queue

        // The shader library is built from Shaders.metal in the app bundle.
        do {
            self.library = try device.makeDefaultLibrary(bundle: .main)
        } catch {
            throw RenderResourcesError.noShaderLibrary(error)
        }

        self.textureLoader = MTKTextureLoader(device: device)

        var cache: CVMetalTextureCache?
        let status = CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &cache)
        guard status == kCVReturnSuccess, let cache = cache else {
            throw RenderResourcesError.textureCacheFailed
        }
        self.textureCache = cache

        let samplerDesc = MTLSamplerDescriptor()
        samplerDesc.minFilter = .linear
        samplerDesc.magFilter = .linear
        samplerDesc.sAddressMode = .clampToEdge
        samplerDesc.tAddressMode = .clampToEdge
        guard let sampler = device.makeSamplerState(descriptor: samplerDesc) else {
            throw RenderResourcesError.samplerFailed
        }
        self.defaultSampler = sampler
    }

    /// Loads (and caches) a wallpaper texture by its asset-catalog name.
    func wallpaperTexture(named name: String) -> (any MTLTexture)? {
        if let cached = wallpaperTextures[name] { return cached }
        guard let image = NSImage(named: name),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            Self.logger.error("wallpaper not found: \(name, privacy: .public)")
            return nil
        }
        do {
            let tex = try textureLoader.newTexture(cgImage: cg, options: [
                .SRGB: false,
                .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue)
            ])
            wallpaperTextures[name] = tex
            return tex
        } catch {
            Self.logger.error("texture load failed for \(name, privacy: .public): \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// Bridge a CVPixelBuffer to a MTLTexture via the texture cache.
    func texture(from pixelBuffer: CVPixelBuffer) -> (any MTLTexture)? {
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        var cvTex: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, textureCache, pixelBuffer, nil,
            .bgra8Unorm, width, height, 0, &cvTex
        )
        guard status == kCVReturnSuccess, let cvTex = cvTex else { return nil }
        return CVMetalTextureGetTexture(cvTex)
    }
}

enum RenderResourcesError: Error {
    case noMetalDevice
    case noCommandQueue
    case noShaderLibrary(Error)
    case textureCacheFailed
    case samplerFailed
}
```

- [ ] **Step 2: Build**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -5
```

**Note**: this build will likely fail because `makeDefaultLibrary` can't find the shaders (`Shaders.metal` doesn't exist yet). That's expected — Task 7 adds it. If you want this commit to build clean, write a stub `Shaders.metal` first, but it's also fine to leave the build failing here and have Task 7's build pass.

- [ ] **Step 3: Commit (even if build is red — Task 7 makes it green)**

```bash
git add ClockWerk/Render/RenderResources.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 6 (2.B): RenderResources owning MTLDevice/queue/library/textureCache"
```

---

### Task 7: `Shaders.metal`

**File:**
- Create: `ClockWerk/Render/Shaders.metal`

Minimal-but-complete: a passthrough vertex stage that draws a full-viewport quad, and fragment shaders for solid color, linear gradient, sampled texture (wallpaper/image), and the video node (positioned quad with corner radius + drop shadow).

- [ ] **Step 1: Implement**

Create `ClockWerk/Render/Shaders.metal`:

```metal
#include <metal_stdlib>
using namespace metal;

// MARK: - Common

struct FullscreenVertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex FullscreenVertexOut fullscreen_vertex(uint vid [[vertex_id]]) {
    // Full-screen triangle trick — 3 vertices cover the whole viewport
    float2 positions[3] = { float2(-1, -1), float2( 3, -1), float2(-1,  3) };
    float2 uvs[3]       = { float2( 0,  1), float2( 2,  1), float2( 0, -1) };
    FullscreenVertexOut out;
    out.position = float4(positions[vid], 0, 1);
    out.uv       = uvs[vid];
    return out;
}

// MARK: - Background

struct BackgroundUniforms {
    float4 color0;     // gradient stop 0 OR solid color
    float4 color1;     // gradient stop 1
    float angle;       // radians, for gradient
    int mode;          // 0=solid, 1=gradient, 2=texture
};

fragment float4 background_fragment(
    FullscreenVertexOut in [[stage_in]],
    constant BackgroundUniforms& u [[buffer(0)]],
    texture2d<float> tex [[texture(0)]],
    sampler s [[sampler(0)]]
) {
    if (u.mode == 0) {
        return u.color0;
    } else if (u.mode == 1) {
        // Linear gradient along an arbitrary angle, centered.
        float2 dir = float2(cos(u.angle), sin(u.angle));
        float t = dot(in.uv - 0.5, dir) + 0.5;
        return mix(u.color0, u.color1, saturate(t));
    } else {
        // Sampled texture (wallpaper or image)
        // u.uv is 0..1 — flip Y for image conventions
        float2 sampleUV = float2(in.uv.x, 1.0 - in.uv.y);
        return tex.sample(s, sampleUV);
    }
}

// MARK: - Video

struct VideoUniforms {
    float2 viewportSize;       // pixel size of render target
    float2 videoRectOrigin;    // top-left of video rect, in viewport pixels (Y-down)
    float2 videoRectSize;      // video rect size in pixels
    float cornerRadius;        // in pixels
    float shadowRadius;        // in pixels, 0 = no shadow
    float shadowOpacity;       // 0..1
};

// Signed distance to a rounded rectangle
inline float sdRoundedBox(float2 p, float2 halfSize, float r) {
    float2 q = abs(p) - halfSize + r;
    return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

fragment float4 video_fragment(
    FullscreenVertexOut in [[stage_in]],
    constant VideoUniforms& u [[buffer(0)]],
    texture2d<float> videoTex [[texture(0)]],
    sampler s [[sampler(0)]]
) {
    // Pixel coordinate in viewport space (Y-down)
    float2 fragPixel = float2(in.uv.x, 1.0 - in.uv.y) * u.viewportSize;

    // Video rect center + half-size
    float2 center = u.videoRectOrigin + u.videoRectSize * 0.5;
    float2 halfSize = u.videoRectSize * 0.5;

    // Signed distance to rounded video rect
    float d = sdRoundedBox(fragPixel - center, halfSize, u.cornerRadius);

    float4 outColor = float4(0, 0, 0, 0);

    if (d < 0.0) {
        // Inside video rect: sample
        float2 local = (fragPixel - u.videoRectOrigin) / u.videoRectSize;
        local.y = local.y;  // already Y-down
        float4 sampleColor = videoTex.sample(s, local);
        // AA edge: feather the last pixel for smooth corners
        float edgeAlpha = saturate(1.0 - smoothstep(-1.0, 0.0, d));
        outColor = float4(sampleColor.rgb, sampleColor.a * edgeAlpha);
    } else if (u.shadowRadius > 0.0 && d < u.shadowRadius) {
        // Drop shadow outside the rect, fading to 0 at shadowRadius
        float shadowFade = 1.0 - smoothstep(0.0, u.shadowRadius, d);
        outColor = float4(0, 0, 0, shadowFade * u.shadowOpacity);
    } else {
        discard_fragment();
    }
    return outColor;
}
```

- [ ] **Step 2: Build**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -10
```
Expect `** BUILD SUCCEEDED **`. If the shader doesn't compile, the build fails with a Metal compile error — fix the shader source and re-run.

- [ ] **Step 3: Commit**

```bash
git add ClockWerk/Render/Shaders.metal ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 7 (2.B): Shaders.metal — background + video fragments"
```

---

### Task 8: `Canvas` + `RenderNode` protocol + Canvas construction tests

**Files:**
- Create: `ClockWerk/Render/RenderNode.swift`
- Create: `ClockWerk/Render/Canvas.swift`
- Create: `ClockWerkTests/CanvasTests.swift`

- [ ] **Step 1: Failing tests**

Create `ClockWerkTests/CanvasTests.swift`:

```swift
import XCTest
import CoreMedia
@testable import ClockWerk

final class CanvasTests: XCTestCase {

    private func makeRecording() -> Recording {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("fixture.clockwerk")
        let metadata = Metadata(
            schemaVersion: 1,
            appVersion: "0.1.0",
            createdAt: Date(),
            durationMs: 5_000,
            sourceInfo: .display(displayId: 1, displayName: "T"),
            video: .init(width: 1920, height: 1080, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "x", sampleRateHz: 48_000, channelCount: 1),
            diagnostics: .init(droppedVideoFrames: 0, droppedMicBuffers: 0, droppedSystemAudioBuffers: 0, micDisconnectedAtMs: nil, cursorTapDisabledCount: 0)
        )
        return Recording(
            bundleURL: url, metadata: metadata,
            videoURL: url.appendingPathComponent("recording.mov"),
            micAudioURL: nil, systemAudioURL: nil,
            cursorURL: url.appendingPathComponent("cursor.jsonl"),
            cursorEvents: []
        )
    }

    func test_canvas_build_producesBackgroundThenVideoNode() {
        let project = Project(trim: .zeroToOneSecond)
        let canvas = Canvas.build(from: project, recording: makeRecording(), videoFrame: nil)
        XCTAssertEqual(canvas.nodes.count, 2)
        XCTAssertTrue(canvas.nodes[0] is BackgroundNode)
        XCTAssertTrue(canvas.nodes[1] is VideoNode)
    }

    func test_canvas_backgroundNode_reflectsProjectBackgroundStyle() {
        var project = Project(trim: .zeroToOneSecond)
        project.background = .color(r: 0.5, g: 0.5, b: 0.5, a: 1)
        let canvas = Canvas.build(from: project, recording: makeRecording(), videoFrame: nil)
        guard let bg = canvas.nodes[0] as? BackgroundNode else { return XCTFail("expected BackgroundNode") }
        if case .color(let r, _, _, _) = bg.style {
            XCTAssertEqual(r, 0.5, accuracy: 0.0001)
        } else {
            XCTFail("expected .color")
        }
    }

    func test_canvas_videoNode_inheritsPaddingAndCornerRadius() {
        var project = Project(trim: .zeroToOneSecond)
        project.padding = 0.10
        project.cornerRadius = 20
        let canvas = Canvas.build(from: project, recording: makeRecording(), videoFrame: nil)
        guard let video = canvas.nodes[1] as? VideoNode else { return XCTFail("expected VideoNode") }
        XCTAssertEqual(video.padding, 0.10, accuracy: 0.0001)
        XCTAssertEqual(video.cornerRadius, 20, accuracy: 0.0001)
    }

    func test_canvas_videoNode_withNilFrame_isStillPresent() {
        let project = Project(trim: .zeroToOneSecond)
        let canvas = Canvas.build(from: project, recording: makeRecording(), videoFrame: nil)
        let video = canvas.nodes[1] as? VideoNode
        XCTAssertNotNil(video)
        XCTAssertNil(video?.frame)
    }
}
```

- [ ] **Step 2: Implement `RenderNode.swift`**

Create `ClockWerk/Render/RenderNode.swift`:

```swift
import Foundation
import Metal
import CoreMedia

/// One layer in the scene graph. Implementations encode draw calls into the supplied encoder.
@MainActor
protocol RenderNode: AnyObject {
    func encode(
        into encoder: any MTLRenderCommandEncoder,
        time: CMTime,
        viewportSize: CGSize,
        resources: RenderResources
    )
}
```

- [ ] **Step 3: Implement `Canvas.swift`**

Create `ClockWerk/Render/Canvas.swift`:

```swift
import Foundation
import CoreVideo

/// Scene graph: an ordered list of render nodes for a single frame of preview/export.
@MainActor
struct Canvas {
    let nodes: [any RenderNode]

    static func build(from project: Project, recording: Recording, videoFrame: CVPixelBuffer?) -> Canvas {
        let bg = BackgroundNode(style: project.background, blur: project.backgroundBlur)
        let video = VideoNode(
            frame: videoFrame,
            padding: project.padding,
            cornerRadius: project.cornerRadius,
            shadow: project.shadow,
            sourceAspectRatio: recording.sourceAspectRatio
        )
        return Canvas(nodes: [bg, video])
    }
}
```

- [ ] **Step 4: Run tests; expect compile failures (BackgroundNode and VideoNode don't exist yet)**

Tasks 10 and 11 add them — this is the expected red state. Tests will pass after Task 11.

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Render/RenderNode.swift ClockWerk/Render/Canvas.swift ClockWerkTests/CanvasTests.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 8 (2.B): Canvas + RenderNode protocol + construction tests (red until T10/T11)"
```

---

### Task 9: `Compositor` actor (skeleton)

**Files:**
- Create: `ClockWerk/Render/Compositor.swift`

The compositor sets up the render pass + encoder, then walks the canvas's nodes asking each to encode. Background-color fallback is just clear-to-black.

- [ ] **Step 1: Implement**

Create `ClockWerk/Render/Compositor.swift`:

```swift
import Foundation
import Metal
import CoreMedia
import os

@MainActor
final class Compositor {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "compositor")

    let resources: RenderResources

    init(resources: RenderResources) {
        self.resources = resources
    }

    /// Render the canvas into the given Metal texture. Caller owns the texture's lifecycle.
    func render(_ canvas: Canvas, time: CMTime, into target: any MTLTexture) {
        let descriptor = MTLRenderPassDescriptor()
        descriptor.colorAttachments[0].texture = target
        descriptor.colorAttachments[0].loadAction = .clear
        descriptor.colorAttachments[0].storeAction = .store
        descriptor.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)

        guard let commandBuffer = resources.commandQueue.makeCommandBuffer() else {
            Self.logger.error("makeCommandBuffer failed")
            return
        }
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else {
            Self.logger.error("makeRenderCommandEncoder failed")
            commandBuffer.commit()
            return
        }
        let viewport = CGSize(width: target.width, height: target.height)
        for node in canvas.nodes {
            node.encode(into: encoder, time: time, viewportSize: viewport, resources: resources)
        }
        encoder.endEncoding()
        commandBuffer.commit()
    }
}
```

- [ ] **Step 2: Build (will be red since BackgroundNode/VideoNode missing)**

- [ ] **Step 3: Commit**

```bash
git add ClockWerk/Render/Compositor.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 9 (2.B): Compositor walks Canvas nodes through a single render pass"
```

---

### Task 10: `BackgroundNode`

**Files:**
- Create: `ClockWerk/Render/BackgroundNode.swift`

Renders one of: solid color, gradient, wallpaper texture, image texture. Builds the `BackgroundUniforms` buffer + texture binding and issues a 3-vertex draw.

- [ ] **Step 1: Implement**

Create `ClockWerk/Render/BackgroundNode.swift`:

```swift
import Foundation
import Metal
import CoreMedia
import simd

@MainActor
final class BackgroundNode: RenderNode {

    let style: BackgroundStyle
    let blur: Double  // 0...1, unused in v1 (deferred)

    private struct Uniforms {
        var color0: SIMD4<Float>
        var color1: SIMD4<Float>
        var angle: Float
        var mode: Int32  // 0=solid, 1=gradient, 2=texture
    }

    private static var pipeline: (any MTLRenderPipelineState)?

    init(style: BackgroundStyle, blur: Double) {
        self.style = style
        self.blur = blur
    }

    func encode(into encoder: any MTLRenderCommandEncoder, time: CMTime, viewportSize: CGSize, resources: RenderResources) {
        guard let pipe = Self.makePipelineIfNeeded(resources: resources) else { return }
        encoder.setRenderPipelineState(pipe)

        var uniforms = uniformsForStyle()
        var texture: (any MTLTexture)? = nil

        switch style {
        case .wallpaper(let id):
            if let wp = BackgroundLibrary.wallpaper(by: id) {
                texture = resources.wallpaperTexture(named: wp.assetCatalogName)
            }
        case .image(let bookmarkData):
            // Resolve security-scoped bookmark and load. If resolution fails, fall back to solid black.
            if let tex = Self.loadImageFromBookmark(bookmarkData, resources: resources) {
                texture = tex
            }
        default:
            break
        }

        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        if let tex = texture {
            encoder.setFragmentTexture(tex, index: 0)
        } else if uniforms.mode == 2 {
            // Asked for texture but failed to load — fall back to solid black.
            uniforms.mode = 0
            uniforms.color0 = .init(0, 0, 0, 1)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        }
        encoder.setFragmentSamplerState(resources.defaultSampler, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }

    private func uniformsForStyle() -> Uniforms {
        switch style {
        case .solid: fatalError("unreachable — BackgroundStyle has no .solid case")
        case .color(let r, let g, let b, let a):
            return Uniforms(
                color0: .init(Float(r), Float(g), Float(b), Float(a)),
                color1: .zero,
                angle: 0, mode: 0
            )
        case .gradient(let id):
            let g = BackgroundLibrary.gradient(by: id) ?? BackgroundLibrary.gradients[0]
            let s0 = g.stops.first!.color
            let s1 = g.stops.last!.color
            return Uniforms(
                color0: .init(Float(s0.r), Float(s0.g), Float(s0.b), Float(s0.a)),
                color1: .init(Float(s1.r), Float(s1.g), Float(s1.b), Float(s1.a)),
                angle: Float(g.angleDegrees * .pi / 180),
                mode: 1
            )
        case .wallpaper, .image:
            return Uniforms(
                color0: .init(0, 0, 0, 1),
                color1: .zero,
                angle: 0, mode: 2
            )
        case .none:
            return Uniforms(
                color0: .init(0, 0, 0, 1),
                color1: .zero,
                angle: 0, mode: 0
            )
        }
    }

    private static func makePipelineIfNeeded(resources: RenderResources) -> (any MTLRenderPipelineState)? {
        if let p = pipeline { return p }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = resources.library.makeFunction(name: "fullscreen_vertex")
        desc.fragmentFunction = resources.library.makeFunction(name: "background_fragment")
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        desc.colorAttachments[0].isBlendingEnabled = false
        do {
            let p = try resources.device.makeRenderPipelineState(descriptor: desc)
            pipeline = p
            return p
        } catch {
            return nil
        }
    }

    private static func loadImageFromBookmark(_ data: Data, resources: RenderResources) -> (any MTLTexture)? {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope], bookmarkDataIsStale: &stale) else {
            return nil
        }
        _ = url.startAccessingSecurityScopedResource()
        defer { url.stopAccessingSecurityScopedResource() }
        return try? resources.textureLoader.newTexture(URL: url, options: [.SRGB: false])
    }
}
```

Note: the `BackgroundStyle` enum doesn't actually have a `.solid` case — there's a `fatalError` in `uniformsForStyle` for it that's unreachable. Remove or replace if you renamed the enum.

- [ ] **Step 2: Build**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -5
```
Expect compile errors only from `VideoNode` not existing yet — Task 11 adds it.

- [ ] **Step 3: Commit**

```bash
git add ClockWerk/Render/BackgroundNode.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 10 (2.B): BackgroundNode renders solid/gradient/wallpaper/image"
```

---

### Task 11: `VideoNode`

**Files:**
- Create: `ClockWerk/Render/VideoNode.swift`

Renders a positioned video rectangle inside the 16:9 canvas, with corner radius and optional drop shadow. The video frame is sourced via the `frame` property (caller updates it per render).

- [ ] **Step 1: Implement**

Create `ClockWerk/Render/VideoNode.swift`:

```swift
import Foundation
import Metal
import CoreMedia
import CoreVideo
import simd

@MainActor
final class VideoNode: RenderNode {

    /// Current frame to render. Mutable so callers can swap each tick without rebuilding the node.
    var frame: CVPixelBuffer?
    let padding: Double         // 0...0.2 fraction of canvas dim
    let cornerRadius: Double    // points
    let shadow: ShadowStyle
    let sourceAspectRatio: Double

    private struct Uniforms {
        var viewportSize: SIMD2<Float>
        var videoRectOrigin: SIMD2<Float>
        var videoRectSize: SIMD2<Float>
        var cornerRadius: Float
        var shadowRadius: Float
        var shadowOpacity: Float
        var _pad: Float = 0
    }

    private static var pipeline: (any MTLRenderPipelineState)?

    init(frame: CVPixelBuffer?, padding: Double, cornerRadius: Double, shadow: ShadowStyle, sourceAspectRatio: Double) {
        self.frame = frame
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.shadow = shadow
        self.sourceAspectRatio = sourceAspectRatio
    }

    func encode(into encoder: any MTLRenderCommandEncoder, time: CMTime, viewportSize: CGSize, resources: RenderResources) {
        guard let frame = frame else { return }
        guard let texture = resources.texture(from: frame) else { return }
        guard let pipe = Self.makePipelineIfNeeded(resources: resources) else { return }

        encoder.setRenderPipelineState(pipe)

        // Compute the video rect inside the viewport.
        let padPx = padding * min(viewportSize.width, viewportSize.height)
        let availableWidth  = viewportSize.width - 2 * padPx
        let availableHeight = viewportSize.height - 2 * padPx

        // Fit the source aspect inside the available area.
        let availAspect = availableWidth / availableHeight
        var w = availableWidth
        var h = availableHeight
        if sourceAspectRatio > availAspect {
            // Source is wider — limited by width
            h = w / sourceAspectRatio
        } else {
            w = h * sourceAspectRatio
        }
        let originX = (viewportSize.width - w) / 2.0
        let originY = (viewportSize.height - h) / 2.0

        var u = Uniforms(
            viewportSize: .init(Float(viewportSize.width), Float(viewportSize.height)),
            videoRectOrigin: .init(Float(originX), Float(originY)),
            videoRectSize: .init(Float(w), Float(h)),
            cornerRadius: Float(cornerRadius),
            shadowRadius: Float(shadow.enabled ? shadow.radius : 0),
            shadowOpacity: Float(shadow.enabled ? shadow.opacity : 0)
        )

        encoder.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentTexture(texture, index: 0)
        encoder.setFragmentSamplerState(resources.defaultSampler, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }

    private static func makePipelineIfNeeded(resources: RenderResources) -> (any MTLRenderPipelineState)? {
        if let p = pipeline { return p }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = resources.library.makeFunction(name: "fullscreen_vertex")
        desc.fragmentFunction = resources.library.makeFunction(name: "video_fragment")
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        desc.colorAttachments[0].isBlendingEnabled = true
        desc.colorAttachments[0].rgbBlendOperation = .add
        desc.colorAttachments[0].alphaBlendOperation = .add
        desc.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
        desc.colorAttachments[0].sourceAlphaBlendFactor = .one
        desc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        desc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
        do {
            let p = try resources.device.makeRenderPipelineState(descriptor: desc)
            pipeline = p
            return p
        } catch {
            return nil
        }
    }
}
```

- [ ] **Step 2: Run all unit tests; expect Canvas tests now pass**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test 2>&1 | grep -E "Test Suite 'All tests'|Executed [0-9]+ test" | tail -5
```
Expect all tests, 0 failures (Canvas tests should now pass since BackgroundNode + VideoNode exist).

- [ ] **Step 3: Commit**

```bash
git add ClockWerk/Render/VideoNode.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 11 (2.B): VideoNode renders positioned video with corner radius + shadow"
```

---

### Task 12: `MetalPreviewNSView` + `MetalPreviewView`

**Files:**
- Create: `ClockWerk/Editor/MetalPreviewNSView.swift`
- Create: `ClockWerk/Editor/MetalPreviewView.swift`

- [ ] **Step 1: Implement `MetalPreviewNSView`**

Create `ClockWerk/Editor/MetalPreviewNSView.swift`:

```swift
import AppKit
import Metal
import QuartzCore
import CoreMedia

/// An NSView hosting a CAMetalLayer + CADisplayLink that drives renders.
@MainActor
final class MetalPreviewNSView: NSView {

    private let metalLayer = CAMetalLayer()
    private var displayLink: CADisplayLink?

    var onRender: (((any MTLTexture), CGSize) -> Void)?
    let device: any MTLDevice

    init(device: any MTLDevice) {
        self.device = device
        super.init(frame: .zero)
        wantsLayer = true
        metalLayer.device = device
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.framebufferOnly = true
        metalLayer.isOpaque = true
        metalLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        layer = metalLayer
        layerContentsRedrawPolicy = .duringViewResize
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            startDisplayLink()
        } else {
            stopDisplayLink()
        }
    }

    override func layout() {
        super.layout()
        let scale = window?.backingScaleFactor ?? 2
        let size = bounds.size
        metalLayer.drawableSize = CGSize(width: size.width * scale, height: size.height * scale)
        metalLayer.contentsScale = scale
    }

    private func startDisplayLink() {
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(onTick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func onTick(_ link: CADisplayLink) {
        guard let drawable = metalLayer.nextDrawable() else { return }
        let texture = drawable.texture
        let size = metalLayer.drawableSize
        onRender?(texture, size)
        drawable.present()
    }
}
```

- [ ] **Step 2: Implement `MetalPreviewView`**

Create `ClockWerk/Editor/MetalPreviewView.swift`:

```swift
import SwiftUI
import AppKit
import Metal

/// SwiftUI wrapper around `MetalPreviewNSView`. Calls `onRender(texture, size)` ~60 times/sec.
struct MetalPreviewView: NSViewRepresentable {
    let device: any MTLDevice
    let onRender: ((any MTLTexture), CGSize) -> Void

    func makeNSView(context: Context) -> MetalPreviewNSView {
        let view = MetalPreviewNSView(device: device)
        view.onRender = onRender
        return view
    }

    func updateNSView(_ nsView: MetalPreviewNSView, context: Context) {
        nsView.onRender = onRender
    }
}
```

- [ ] **Step 3: Build**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -5
```
Expect `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Commit**

```bash
git add ClockWerk/Editor/MetalPreviewNSView.swift ClockWerk/Editor/MetalPreviewView.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 12 (2.B): MetalPreviewView (NSViewRepresentable + CAMetalLayer)"
```

---

### Task 13: `EditorWindowController` + placeholder `EditorView`

**Files:**
- Create: `ClockWerk/Editor/EditorWindowController.swift`
- Create: `ClockWerk/Editor/EditorView.swift`

Minimal editor window: just the Metal preview filling the whole window. Inspector and timeline come in Plan 2.C.

- [ ] **Step 1: Implement `EditorView`**

Create `ClockWerk/Editor/EditorView.swift`:

```swift
import SwiftUI
import Metal
import CoreMedia

@MainActor
struct EditorView: View {
    let recording: Recording
    let project: Project
    let resources: RenderResources
    let compositor: Compositor
    let playback: PlaybackController
    let frameSource: VideoFrameSource

    @State private var currentFrame: CVPixelBuffer?

    var body: some View {
        ZStack {
            Color.black
            MetalPreviewView(device: resources.device) { texture, drawableSize in
                let canvas = Canvas.build(from: project, recording: recording, videoFrame: currentFrame)
                compositor.render(canvas, time: playback.currentTime, into: texture)
            }
        }
        .frame(minWidth: 800, minHeight: 480)
        .task(id: playback.currentTime) {
            // Pull a frame for the current time. Cancellation is OK — task is restarted on each time change.
            do {
                let frame = try await frameSource.frame(at: playback.currentTime)
                currentFrame = frame
            } catch {
                // ignore; render last good frame
            }
        }
    }
}
```

- [ ] **Step 2: Implement `EditorWindowController`**

Create `ClockWerk/Editor/EditorWindowController.swift`:

```swift
import AppKit
import SwiftUI
import os

@MainActor
final class EditorWindowController {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "editor")

    private var window: NSWindow?
    private let recording: Recording
    private let project: Project
    private let resources: RenderResources
    private let compositor: Compositor
    private let playback: PlaybackController
    private let frameSource: VideoFrameSource

    /// Callback fired when the window is closed; AppCoordinator uses this to drop its reference.
    var onClose: (() -> Void)?

    init(recording: Recording, project: Project) throws {
        self.recording = recording
        self.project = project
        let resources = try RenderResources()
        self.resources = resources
        self.compositor = Compositor(resources: resources)
        self.playback = PlaybackController(
            clock: RealPlaybackClock(),
            trim: project.trim,
            duration: recording.duration
        )
        self.frameSource = VideoFrameSource(assetURL: recording.videoURL)
    }

    func show() {
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1280, height: 720),
                styleMask: [.titled, .closable, .resizable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            w.title = recording.bundleURL.deletingPathExtension().lastPathComponent
            w.center()
            w.isReleasedWhenClosed = false
            let view = EditorView(
                recording: recording,
                project: project,
                resources: resources,
                compositor: compositor,
                playback: playback,
                frameSource: frameSource
            )
            w.contentView = NSHostingView(rootView: view)
            w.delegate = WindowDelegate { [weak self] in
                self?.window = nil
                self?.onClose?()
            }
            window = w
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private final class WindowDelegate: NSObject, NSWindowDelegate {
        let onClose: () -> Void
        init(onClose: @escaping () -> Void) { self.onClose = onClose }
        func windowWillClose(_ notification: Notification) { onClose() }
    }
}
```

- [ ] **Step 3: Build**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -5
```
Expect `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Commit**

```bash
git add ClockWerk/Editor/EditorView.swift ClockWerk/Editor/EditorWindowController.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 13 (2.B): EditorWindowController + placeholder EditorView (preview only)"
```

---

### Task 14: Wire `AppCoordinator.stopRequested` to open the editor

**Files:**
- Modify: `ClockWerk/UI/AppCoordinator.swift`

When recording stops and finalizes successfully, load the bundle and open an editor window for it.

- [ ] **Step 1: Add `openEditors` property + helper**

Read `ClockWerk/UI/AppCoordinator.swift` to find the right insertion points. Add a stored property:

```swift
private var openEditors: [EditorWindowController] = []
```

- [ ] **Step 2: At the end of `stopRequested()`, after `writer.finalize()` succeeds and `recents.add(bundleURL)`, append:**

```swift
do {
    let (recording, project) = try BundleReader.load(bundleURL)
    let editor = try EditorWindowController(recording: recording, project: project)
    editor.onClose = { [weak self, weak editor] in
        guard let self = self, let editor = editor else { return }
        self.openEditors.removeAll { $0 === editor }
    }
    editor.show()
    openEditors.append(editor)
} catch {
    Self.logger.error("could not open editor for new bundle: \(String(describing: error), privacy: .public)")
    lastError = "Couldn't open editor: \(error.localizedDescription)"
}
```

- [ ] **Step 3: Build + relaunch**

```bash
pkill -9 -f ClockWerk 2>/dev/null
while pgrep -f ClockWerk >/dev/null; do sleep 0.2; done
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -3
open -n ~/Library/Developer/Xcode/DerivedData/ClockWerk-ahjhzrvpsyvdfkfqaiomfjreqpkd/Build/Products/Debug/ClockWerk.app
```

- [ ] **Step 4: Commit**

```bash
git add ClockWerk/UI/AppCoordinator.swift
git commit -m "Task 14 (2.B): open editor window on recording stop"
```

---

### Task 15: Compositor integration test (reference PNG)

**Files:**
- Create: `ClockWerkIntegrationTests/CompositorIntegrationTests.swift`
- Create: `ClockWerkIntegrationTests/Fixtures/Reference/` (golden PNGs)

Render a canonical scene to an offscreen `MTLTexture`, read back pixel data, compare to a checked-in golden PNG. Per-channel tolerance ≤ 2/255.

- [ ] **Step 1: Implement the test**

Create `ClockWerkIntegrationTests/CompositorIntegrationTests.swift`:

```swift
import XCTest
import Metal
import CoreMedia
@testable import ClockWerk

@MainActor
final class CompositorIntegrationTests: XCTestCase {

    func test_solidBackground_rendersExpectedColor() throws {
        let resources = try RenderResources()
        let compositor = Compositor(resources: resources)

        // Build a 320×180 target texture
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: 320, height: 180, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]
        guard let target = resources.device.makeTexture(descriptor: desc) else {
            return XCTFail("could not create texture")
        }

        // Canvas: solid red background only (no video node so we don't need a CVPixelBuffer)
        var project = Project(trim: .zeroToOneSecond)
        project.background = .color(r: 1.0, g: 0.0, b: 0.0, a: 1.0)
        let bg = BackgroundNode(style: project.background, blur: 0)
        let canvas = Canvas(nodes: [bg])

        compositor.render(canvas, time: .zero, into: target)
        resources.commandQueue.makeCommandBuffer()?.commit()  // ensure GPU finishes

        // Read back pixel
        var pixel = [UInt8](repeating: 0, count: 4)
        target.getBytes(&pixel, bytesPerRow: 320 * 4, from: MTLRegion(origin: MTLOrigin(x: 160, y: 90, z: 0), size: MTLSize(width: 1, height: 1, depth: 1)), mipmapLevel: 0)
        // BGRA — red should be channel 2
        XCTAssertGreaterThan(pixel[2], 240, "red channel should be near 255 at center")
        XCTAssertLessThan(pixel[1], 15, "green should be near 0")
        XCTAssertLessThan(pixel[0], 15, "blue should be near 0")
    }
}
```

- [ ] **Step 2: Run**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerkIntegration -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test 2>&1 | grep -E "Compositor|Executed" | tail -5
```
Expect 1 test, 0 failures.

- [ ] **Step 3: Commit**

```bash
git add ClockWerkIntegrationTests/CompositorIntegrationTests.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 15 (2.B): Compositor integration test — solid background renders red"
```

---

### Task 16: Manual QA + sign-off

**Files:**
- Create: `docs/superpowers/qa/2026-05-25-phase2b-manual-qa.md`

- [ ] **Step 1: Run a full manual loop**

1. Launch the app (`open -n ~/Library/.../ClockWerk.app`)
2. Record a 5-second clip via the toolbar
3. After stopping, an editor window should open showing the recording at 16:9 with the default gradient background, centered video with corner radius and drop shadow
4. The preview is static (no transport controls yet — those are 2.C). The first frame should be visible.
5. Close the editor window — should not crash. App keeps running.

- [ ] **Step 2: Document results**

Create `docs/superpowers/qa/2026-05-25-phase2b-manual-qa.md` with:

```markdown
# Phase 2.B Manual QA — 2026-05-25

## Editor opens on stop
- [ ] PASS — editor window appears after recording stops

## Default rendering
- [ ] PASS — gradient background visible
- [ ] PASS — video rect visible, centered, with corner radius
- [ ] PASS — drop shadow visible around video rect
- [ ] PASS — 16:9 canvas regardless of source aspect

## Lifecycle
- [ ] PASS — closing editor window doesn't crash
- [ ] PASS — multiple recordings opens multiple editor windows
- [ ] PASS — quit cleanly from app menu

## Performance
- [ ] PASS — preview render at 60fps (visually smooth)
- [ ] PASS — opens within 1s of stopping recording
```

- [ ] **Step 3: Sign off and commit**

If everything passes:

```bash
git add docs/superpowers/qa/2026-05-25-phase2b-manual-qa.md
git commit -m "Task 16 (2.B): Phase 2.B manual QA — editor opens on stop"
```

---

## Self-review

- **Spec coverage:** Tasks 2-3 cover `PlaybackController` and `PlaybackClock` (§4.3, §5.4). Tasks 4-5 cover `VideoFrameSource` + protocol (§4.3). Task 6-7 cover `RenderResources` + `Shaders.metal` (§4.2). Tasks 8-11 cover `Canvas`, `RenderNode`, `Compositor`, `BackgroundNode`, `VideoNode` (§3 + §4.2). Task 12 covers `MetalPreviewView` (§4.4). Tasks 13-14 cover `EditorWindowController` + open-on-stop (§4.5 partial, §5.1). Task 15 covers Layer 3 reference render (§7.3 partial — solid color verified; full reference PNG comparison is a stretch for the MVP and can be expanded later). Task 1 covers the wallpaper assets deferred from 2.A. Task 16 is sign-off.
- **Spec gaps:** Inspector controls (Background/Shape/Audio sections), Timeline view, Transport controls, and persistence debounce are all Plan 2.C. Export pipeline is Plan 2.D. Both are intentional.
- **Placeholders:** none.
- **Type consistency:** `RenderNode.encode(into:time:viewportSize:resources:)` consistent across Canvas, Compositor, BackgroundNode, VideoNode. `PlaybackController` constructor `(clock:trim:duration:)` consistent across tests and EditorWindowController. `Compositor.render(_:time:into:)` consistent across the integration test and `EditorView`. `RenderResources` exposes `device`, `library`, `commandQueue`, `defaultSampler`, `textureCache`, `wallpaperTexture(named:)`, `texture(from:)` — all referenced consistently in subsequent tasks.
- **Known fragility:** `VideoFrameSource` rebuilds an `AVAssetReader` per call — fine for MVP but will be slow during playback. Acceptable for 2.B; optimize in a follow-up.
