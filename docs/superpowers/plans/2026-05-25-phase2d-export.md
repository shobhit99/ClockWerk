# Phase 2.D — MP4 Export Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Wire the Export button in the editor's title bar to produce a playable MP4. The video is rendered through the same Metal compositor used by the preview (so WYSIWYG). Audio is mixed from `mic.m4a` + `system.m4a` with the per-track volumes the user set in the inspector. Export runs in the background with a cancellable progress sheet.

**Architecture:** `ExportPipeline` actor orchestrates two parallel tasks: a video render loop that iterates the trimmed range frame-by-frame at `settings.fps`, renders each frame through `Compositor` into a `CVPixelBuffer` from a Metal-compatible pool, and feeds it to `AVAssetWriterInputPixelBufferAdaptor`; and an audio task that uses `AVMutableComposition` + `AVAudioMix` to combine mic + system with their volumes, reads PCM via `AVAssetReader`, and appends to the writer's audio input. The `AVAssetWriter` outputs an MP4 (H.264 default, HEVC optional). An `ExportSheet` SwiftUI modal drives the lifecycle: pick output URL → in-progress with percent + cancel → done with "Reveal in Finder" / "Open" / "Done".

**Tech Stack:** AVFoundation (`AVAssetWriter`, `AVAssetWriterInputPixelBufferAdaptor`, `AVAssetReader`, `AVMutableComposition`, `AVAudioMix`), CoreVideo (`CVPixelBufferPool`, `CVMetalTextureCache`), Metal (existing `Compositor`), SwiftUI (sheet, progress bar), AppKit (`NSSavePanel`).

**Reference spec:** `docs/superpowers/specs/2026-05-25-phase2-editor-design.md` (§4.7 Export pipeline, §5.6 Export flow, §6 Error handling for export).

---

## File map

```
ClockWerk/
└── Export/
    ├── ExportSettings.swift             NEW — value type for codec / resolution / bitrate
    ├── AudioExportMixer.swift           NEW — produces mixed PCM samples
    └── ExportPipeline.swift             NEW — actor; runs the offline render

ClockWerk/Editor/
├── ExportSheet.swift                    NEW — SwiftUI modal (idle / in-progress / done states)
├── EditorView.swift                     MODIFY — wire Export button
└── EditorViewModel.swift                MODIFY — owns export-in-progress state

ClockWerkTests/
└── ExportSettingsTests.swift            NEW — small round-trip + default checks
```

No integration test for the full export in this plan (it needs a real recording bundle and is slow). The Phase 2.B `CompositorIntegrationTests` already validates the Metal pipeline; this plan trusts that and exercises end-to-end via manual QA.

---

## Task index

| # | Task |
|---|------|
| 1 | `ExportSettings` + `ExportCodec` value types + tests |
| 2 | `AudioExportMixer` (composition-based mic+system mixing) |
| 3 | `ExportPipeline` actor (video render loop + audio task + AVAssetWriter) |
| 4 | `ExportSheet` UI + EditorView wiring (button enabled, sheet flow) |
| 5 | Manual QA: record → trim → style → export → MP4 plays in QuickTime |

---

### Task 1: `ExportSettings` + `ExportCodec`

**Files:**
- Create: `ClockWerk/Export/ExportSettings.swift`
- Create: `ClockWerkTests/ExportSettingsTests.swift`

- [ ] **Step 1: Failing tests**

Create `ClockWerkTests/ExportSettingsTests.swift`:

```swift
import XCTest
@testable import ClockWerk

final class ExportSettingsTests: XCTestCase {

    func test_defaultSettings_are1080pH264At60Fps() {
        let s = ExportSettings(outputURL: URL(fileURLWithPath: "/tmp/x.mp4"))
        XCTAssertEqual(s.resolution.width, 1920)
        XCTAssertEqual(s.resolution.height, 1080)
        XCTAssertEqual(s.fps, 60)
        XCTAssertEqual(s.codec, .h264)
        XCTAssertEqual(s.bitrate, 10_000_000)
        XCTAssertTrue(s.includeAudio)
    }

    func test_codec_avFoundationStringMatchesExpected() {
        XCTAssertEqual(ExportCodec.h264.avFoundationCodecString, "avc1")
        XCTAssertEqual(ExportCodec.hevc.avFoundationCodecString, "hvc1")
    }

    func test_resolutionPreset_1080pAndHevc4K_haveExpectedDimensions() {
        XCTAssertEqual(ExportResolution.hd1080.size, CGSize(width: 1920, height: 1080))
        XCTAssertEqual(ExportResolution.uhd4k.size, CGSize(width: 3840, height: 2160))
        XCTAssertEqual(ExportResolution.hd720.size, CGSize(width: 1280, height: 720))
    }
}
```

- [ ] **Step 2: Run, expect compile error**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test 2>&1 | tail -5
```

- [ ] **Step 3: Implement `ExportSettings.swift`**

Create `ClockWerk/Export/ExportSettings.swift`:

```swift
import Foundation
import AVFoundation

struct ExportSettings: Equatable, Sendable {
    var outputURL: URL
    var resolution: CGSize = CGSize(width: 1920, height: 1080)
    var bitrate: Int = 10_000_000
    var fps: Int = 60
    var codec: ExportCodec = .h264
    var includeAudio: Bool = true
}

enum ExportCodec: String, CaseIterable, Sendable {
    case h264
    case hevc

    var displayName: String {
        switch self {
        case .h264: return "H.264"
        case .hevc: return "HEVC"
        }
    }

    /// The string-form AVFoundation codec identifier (used for AVVideoCodecKey).
    var avFoundationCodecString: String {
        switch self {
        case .h264: return AVVideoCodecType.h264.rawValue
        case .hevc: return AVVideoCodecType.hevc.rawValue
        }
    }
}

enum ExportResolution: String, CaseIterable, Sendable {
    case hd720
    case hd1080
    case uhd4k

    var displayName: String {
        switch self {
        case .hd720:  return "720p (1280×720)"
        case .hd1080: return "1080p (1920×1080)"
        case .uhd4k:  return "4K (3840×2160)"
        }
    }

    var size: CGSize {
        switch self {
        case .hd720:  return CGSize(width: 1280, height: 720)
        case .hd1080: return CGSize(width: 1920, height: 1080)
        case .uhd4k:  return CGSize(width: 3840, height: 2160)
        }
    }

    static func from(size: CGSize) -> ExportResolution {
        for r in allCases where r.size == size { return r }
        return .hd1080
    }
}
```

- [ ] **Step 4: Run + commit**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test 2>&1 | grep -E "ExportSettings|Executed" | tail -5
git add ClockWerk/Export/ExportSettings.swift ClockWerkTests/ExportSettingsTests.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 1 (2.D): ExportSettings + ExportCodec + ExportResolution"
```
Expect 3 tests, 0 failures.

---

### Task 2: `AudioExportMixer`

**Files:**
- Create: `ClockWerk/Export/AudioExportMixer.swift`

Approach: build an `AVMutableComposition` with one or two audio tracks (mic and/or system from the recording bundle), apply an `AVAudioMix` with per-track volume from `Project.audio`, then expose a method that creates an `AVAssetReader` over the composition to read mixed PCM samples. Caller (the `ExportPipeline`) consumes samples and appends to the writer's audio input.

If `Project.audio.includeAudio` is false (both muted, no sources) — return nil reader; export produces a silent video.

- [ ] **Step 1: Implement `AudioExportMixer.swift`**

```swift
import Foundation
import AVFoundation
import CoreMedia
import os

/// Produces mixed PCM audio samples from a recording's mic.m4a + system.m4a according
/// to a Project.audio volume mix. The caller drives consumption via the returned reader.
actor AudioExportMixer {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "audioMixer")

    /// Builds the mixed audio reader for the trimmed range.
    /// Returns nil if there is no audio to mix (no source files OR both muted).
    static func buildReader(
        recording: Recording,
        audio: AudioMix,
        trim: TrimRange
    ) async throws -> (reader: AVAssetReader, output: AVAssetReaderAudioMixOutput)? {

        // Determine which sources are active
        let micURL: URL? = (audio.effectiveMicVolume > 0) ? recording.micAudioURL : nil
        let sysURL: URL? = (audio.effectiveSystemVolume > 0) ? recording.systemAudioURL : nil

        guard micURL != nil || sysURL != nil else { return nil }

        let composition = AVMutableComposition()
        var addedTracks: [(AVMutableCompositionTrack, Float)] = []
        let trimRange = CMTimeRange(start: trim.inTime, end: trim.outTime)

        if let url = micURL {
            let asset = AVURLAsset(url: url)
            let audioTracks = try await asset.loadTracks(withMediaType: .audio)
            if let srcTrack = audioTracks.first,
               let compTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                let assetDuration = try await asset.load(.duration)
                let effectiveRange = trimRange.intersection(CMTimeRange(start: .zero, end: assetDuration))
                if effectiveRange.duration > .zero {
                    try compTrack.insertTimeRange(effectiveRange, of: srcTrack, at: effectiveRange.start)
                    addedTracks.append((compTrack, Float(audio.effectiveMicVolume)))
                }
            }
        }

        if let url = sysURL {
            let asset = AVURLAsset(url: url)
            let audioTracks = try await asset.loadTracks(withMediaType: .audio)
            if let srcTrack = audioTracks.first,
               let compTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                let assetDuration = try await asset.load(.duration)
                let effectiveRange = trimRange.intersection(CMTimeRange(start: .zero, end: assetDuration))
                if effectiveRange.duration > .zero {
                    try compTrack.insertTimeRange(effectiveRange, of: srcTrack, at: effectiveRange.start)
                    addedTracks.append((compTrack, Float(audio.effectiveSystemVolume)))
                }
            }
        }

        guard !addedTracks.isEmpty else { return nil }

        // Build the audio mix with per-track volume parameters
        let mix = AVMutableAudioMix()
        mix.inputParameters = addedTracks.map { track, volume in
            let p = AVMutableAudioMixInputParameters(track: track)
            p.setVolume(volume, at: .zero)
            return p
        }

        // Reader
        let reader = try AVAssetReader(asset: composition)
        let outputSettings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        let output = AVAssetReaderAudioMixOutput(audioTracks: composition.tracks(withMediaType: .audio), audioSettings: outputSettings)
        output.audioMix = mix
        output.alwaysCopiesSampleData = false

        // Trim the reader's time range to the composition's natural range
        reader.timeRange = CMTimeRange(start: trim.inTime, end: trim.outTime)
        guard reader.canAdd(output) else {
            logger.error("audio reader cannot add output")
            return nil
        }
        reader.add(output)

        guard reader.startReading() else {
            logger.error("audio reader failed to start: \(String(describing: reader.error), privacy: .public)")
            return nil
        }
        return (reader, output)
    }
}
```

- [ ] **Step 2: Build + commit**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -3
git add ClockWerk/Export/AudioExportMixer.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 2 (2.D): AudioExportMixer builds composition + AVAudioMix for mic+system"
```

---

### Task 3: `ExportPipeline` actor

**Files:**
- Create: `ClockWerk/Export/ExportPipeline.swift`

Orchestrates the export. Creates an `AVAssetWriter` with video + audio inputs; spawns two concurrent tasks (video render loop + audio sample loop); awaits completion; calls `finishWriting`. Reports progress through the supplied closure. Cancellation deletes the partial output.

- [ ] **Step 1: Implement `ExportPipeline.swift`**

```swift
import Foundation
import AVFoundation
import CoreMedia
import CoreVideo
import Metal
import os

actor ExportPipeline {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "export")

    enum ExportError: Error {
        case writerSetupFailed(underlying: Error?)
        case writerFinishFailed(underlying: Error?)
        case cancelled
        case videoRenderFailed(reason: String)
    }

    /// Export the project to MP4. `progress` is called with a value in 0...1.
    /// Throws `ExportError.cancelled` if the task is cancelled.
    static func export(
        project: Project,
        recording: Recording,
        settings: ExportSettings,
        resources: RenderResources,
        compositor: Compositor,
        progress: @Sendable @MainActor (Double) -> Void
    ) async throws -> URL {

        let outputURL = settings.outputURL
        try? FileManager.default.removeItem(at: outputURL)

        // ---- Writer setup ----

        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        } catch {
            throw ExportError.writerSetupFailed(underlying: error)
        }
        writer.shouldOptimizeForNetworkUse = true
        writer.movieTimeScale = 600

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: settings.codec.avFoundationCodecString,
            AVVideoWidthKey: Int(settings.resolution.width),
            AVVideoHeightKey: Int(settings.resolution.height),
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: settings.bitrate,
                AVVideoExpectedSourceFrameRateKey: settings.fps,
                AVVideoMaxKeyFrameIntervalKey: settings.fps * 2,
                AVVideoProfileLevelKey: settings.codec == .h264
                    ? AVVideoProfileLevelH264HighAutoLevel
                    : (kVTProfileLevel_HEVC_Main_AutoLevel as String)
            ] as [String: Any]
        ]
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = false

        let pixelBufferAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(settings.resolution.width),
            kCVPixelBufferHeightKey as String: Int(settings.resolution.height),
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]
        ]
        let pixelBufferAdaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: videoInput,
            sourcePixelBufferAttributes: pixelBufferAttrs
        )

        guard writer.canAdd(videoInput) else { throw ExportError.writerSetupFailed(underlying: nil) }
        writer.add(videoInput)

        // Audio input — built only if mixer produces a reader
        let audioReaderInfo: (reader: AVAssetReader, output: AVAssetReaderAudioMixOutput)? = settings.includeAudio
            ? try await AudioExportMixer.buildReader(recording: recording, audio: project.audio, trim: project.trim)
            : nil

        var audioInput: AVAssetWriterInput?
        if audioReaderInfo != nil {
            let audioSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 48_000,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 192_000
            ]
            let aInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            aInput.expectsMediaDataInRealTime = false
            if writer.canAdd(aInput) {
                writer.add(aInput)
                audioInput = aInput
            }
        }

        guard writer.startWriting() else {
            throw ExportError.writerSetupFailed(underlying: writer.error)
        }
        writer.startSession(atSourceTime: .zero)

        // ---- Compute frame count + time helpers ----

        let trim = project.trim
        let durationSeconds = CMTimeGetSeconds(trim.duration)
        let totalFrames = max(1, Int((durationSeconds * Double(settings.fps)).rounded()))
        let frameDuration = CMTime(value: 1, timescale: CMTimeScale(settings.fps))

        // ---- Spawn concurrent tasks ----

        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                // Video render
                group.addTask {
                    let frameSource = VideoFrameSource(assetURL: recording.videoURL)
                    let videoQueue = DispatchQueue(label: "com.shobhit.clockwerk.export.video")
                    var frameIndex = 0

                    // Drive via expectsMediaDataInRealTime=false: we call requestMediaDataWhenReady-style manually
                    while frameIndex < totalFrames {
                        if Task.isCancelled { throw ExportError.cancelled }

                        // Wait for input to become ready (cooperative)
                        while !videoInput.isReadyForMoreMediaData {
                            try await Task.sleep(nanoseconds: 5_000_000) // 5ms
                            if Task.isCancelled { throw ExportError.cancelled }
                        }

                        let sourceTime = CMTimeAdd(trim.inTime, CMTimeMultiplyByRatio(frameDuration, multiplier: Int32(frameIndex), divisor: 1))
                        guard let sourceFrame = try? await frameSource.frame(at: sourceTime) else {
                            // skip; advance
                            frameIndex += 1
                            continue
                        }

                        // Allocate a pixel buffer from the adaptor pool, render compositor into it
                        guard let pool = pixelBufferAdaptor.pixelBufferPool else {
                            throw ExportError.videoRenderFailed(reason: "no pixel buffer pool")
                        }
                        var outBuffer: CVPixelBuffer?
                        let status = CVPixelBufferPoolCreatePixelBuffer(nil, pool, &outBuffer)
                        guard status == kCVReturnSuccess, let outBuffer = outBuffer else {
                            throw ExportError.videoRenderFailed(reason: "CVPixelBufferPoolCreatePixelBuffer failed: \(status)")
                        }

                        // Bridge outBuffer → MTLTexture (writable render target)
                        guard let metalTexture = await Self.makeRenderTarget(from: outBuffer, resources: resources) else {
                            throw ExportError.videoRenderFailed(reason: "could not bridge CVPixelBuffer to MTLTexture")
                        }

                        // Build canvas with this frame, render
                        await MainActor.run {
                            let canvas = Canvas.build(from: project, recording: recording, videoFrame: sourceFrame)
                            compositor.render(canvas, time: sourceTime, into: metalTexture)
                        }

                        let outputPTS = CMTimeMultiplyByRatio(frameDuration, multiplier: Int32(frameIndex), divisor: 1)
                        if !pixelBufferAdaptor.append(outBuffer, withPresentationTime: outputPTS) {
                            Self.logger.error("pixel buffer append failed at frame \(frameIndex)")
                        }

                        frameIndex += 1

                        // Report progress on main
                        let p = Double(frameIndex) / Double(totalFrames)
                        await MainActor.run { progress(p) }
                    }
                    videoInput.markAsFinished()
                }

                // Audio (only if we have a reader)
                if let (audioReader, audioOutput) = audioReaderInfo, let aInput = audioInput {
                    group.addTask {
                        while true {
                            if Task.isCancelled { throw ExportError.cancelled }
                            while !aInput.isReadyForMoreMediaData {
                                try await Task.sleep(nanoseconds: 5_000_000)
                                if Task.isCancelled { throw ExportError.cancelled }
                            }
                            guard let sample = audioOutput.copyNextSampleBuffer() else { break }
                            // Rebase PTS to start at 0 (was offset to trim.inTime)
                            let originalPTS = CMSampleBufferGetPresentationTimeStamp(sample)
                            let rebasedPTS = CMTimeSubtract(originalPTS, trim.inTime)
                            var timing = CMSampleTimingInfo(
                                duration: CMSampleBufferGetDuration(sample),
                                presentationTimeStamp: rebasedPTS,
                                decodeTimeStamp: .invalid
                            )
                            var rebased: CMSampleBuffer?
                            CMSampleBufferCreateCopyWithNewTiming(
                                allocator: nil,
                                sampleBuffer: sample,
                                sampleTimingEntryCount: 1,
                                sampleTimingArray: &timing,
                                sampleBufferOut: &rebased
                            )
                            if let rebased = rebased {
                                _ = aInput.append(rebased)
                            } else {
                                _ = aInput.append(sample)
                            }
                        }
                        aInput.markAsFinished()
                        audioReader.cancelReading()
                    }
                }

                try await group.waitForAll()
            }
        } catch is CancellationError {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: outputURL)
            throw ExportError.cancelled
        } catch let e as ExportError {
            if case .cancelled = e {
                writer.cancelWriting()
                try? FileManager.default.removeItem(at: outputURL)
            }
            throw e
        } catch {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: outputURL)
            throw error
        }

        // Finalize
        await writer.finishWriting()
        if writer.status == .failed {
            throw ExportError.writerFinishFailed(underlying: writer.error)
        }
        return outputURL
    }

    /// Bridge a CVPixelBuffer to a writable MTLTexture (render target).
    @MainActor
    private static func makeRenderTarget(from pixelBuffer: CVPixelBuffer, resources: RenderResources) -> (any MTLTexture)? {
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        var cvTex: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault,
            resources.textureCache,
            pixelBuffer,
            nil,
            .bgra8Unorm,
            width, height, 0,
            &cvTex
        )
        guard status == kCVReturnSuccess, let cvTex = cvTex else { return nil }
        return CVMetalTextureGetTexture(cvTex)
    }
}
```

- [ ] **Step 2: Build**

```bash
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -5
```
Expect `** BUILD SUCCEEDED **`. Swift 6 concurrency may flag the MainActor.run inside the actor (audio path) or the closure captures — document any adjustments.

- [ ] **Step 3: Commit**

```bash
git add ClockWerk/Export/ExportPipeline.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 3 (2.D): ExportPipeline — concurrent video render + audio mix → MP4"
```

---

### Task 4: `ExportSheet` UI + EditorView wiring

**Files:**
- Create: `ClockWerk/Editor/ExportSheet.swift`
- Modify: `ClockWerk/Editor/EditorView.swift`
- Modify: `ClockWerk/Editor/EditorViewModel.swift`

The sheet has three states:
- **Idle**: form (resolution dropdown / codec dropdown / bitrate field) + "Choose location…" → NSSavePanel → "Export" button
- **InProgress**: progress bar with percent, "Cancel" button
- **Done**: "Reveal in Finder" / "Open" / "Done" buttons

State + cancellation lives on `EditorViewModel`.

- [ ] **Step 1: Add export state to `EditorViewModel`**

Modify `ClockWerk/Editor/EditorViewModel.swift` to add:

```swift
enum ExportPhase: Equatable {
    case idle
    case inProgress(Double)
    case done(URL)
    case failed(String)
}

@Published var exportPhase: ExportPhase = .idle
private var exportTask: Task<Void, Never>?

func startExport(settings: ExportSettings) {
    guard exportTask == nil else { return }
    exportPhase = .inProgress(0)
    exportTask = Task { [recording, project, resources, compositor] in
        do {
            let url = try await ExportPipeline.export(
                project: project,
                recording: recording,
                settings: settings,
                resources: resources,
                compositor: compositor,
                progress: { @MainActor [weak self] p in
                    self?.exportPhase = .inProgress(p)
                }
            )
            await MainActor.run {
                self.exportPhase = .done(url)
                self.exportTask = nil
            }
        } catch ExportPipeline.ExportError.cancelled {
            await MainActor.run {
                self.exportPhase = .idle
                self.exportTask = nil
            }
        } catch {
            await MainActor.run {
                self.exportPhase = .failed(error.localizedDescription)
                self.exportTask = nil
            }
        }
    }
}

func cancelExport() {
    exportTask?.cancel()
    // exportPhase will reset to .idle in the cancellation catch
}
```

If Swift 6 strict concurrency forces tweaks to the capture list, adapt.

- [ ] **Step 2: Implement `ExportSheet.swift`**

Create `ClockWerk/Editor/ExportSheet.swift`:

```swift
import SwiftUI
import AppKit

@MainActor
struct ExportSheet: View {
    @ObservedObject var viewModel: EditorViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var resolution: ExportResolution = .hd1080
    @State private var codec: ExportCodec = .h264
    @State private var bitrateMbps: Double = 10
    @State private var pickedURL: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Export").font(.title2).bold()

            switch viewModel.exportPhase {
            case .idle:
                idleView
            case .inProgress(let p):
                inProgressView(progress: p)
            case .done(let url):
                doneView(url: url)
            case .failed(let msg):
                failedView(message: msg)
            }
        }
        .padding(24)
        .frame(width: 460)
    }

    private var idleView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Resolution", selection: $resolution) {
                ForEach(ExportResolution.allCases, id: \.self) { r in
                    Text(r.displayName).tag(r)
                }
            }
            Picker("Codec", selection: $codec) {
                ForEach(ExportCodec.allCases, id: \.self) { c in
                    Text(c.displayName).tag(c)
                }
            }
            HStack {
                Text("Bitrate")
                Slider(value: $bitrateMbps, in: 2...40, step: 1)
                Text("\(Int(bitrateMbps)) Mbps")
                    .font(.system(.caption, design: .monospaced))
                    .frame(width: 80, alignment: .trailing)
            }

            HStack {
                Button("Choose location…") { pickOutputURL() }
                Spacer()
                Text(pickedURL?.lastPathComponent ?? "No file selected")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Export") {
                    guard let url = pickedURL else { return }
                    let settings = ExportSettings(
                        outputURL: url,
                        resolution: resolution.size,
                        bitrate: Int(bitrateMbps * 1_000_000),
                        fps: 60,
                        codec: codec,
                        includeAudio: true
                    )
                    viewModel.startExport(settings: settings)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(pickedURL == nil)
            }
        }
    }

    private func inProgressView(progress: Double) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ProgressView(value: progress)
            Text("\(Int(progress * 100))%")
                .font(.system(.body, design: .monospaced))
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { viewModel.cancelExport() }
            }
        }
    }

    private func doneView(url: URL) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Export complete: \(url.lastPathComponent)")
            HStack {
                Spacer()
                Button("Reveal in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
                Button("Open") {
                    NSWorkspace.shared.open(url)
                }
                Button("Done") {
                    viewModel.exportPhase = .idle
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func failedView(message: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Export failed").font(.headline)
            Text(message).font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("OK") {
                    viewModel.exportPhase = .idle
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func pickOutputURL() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = viewModel.recording.bundleURL.deletingPathExtension().lastPathComponent + ".mp4"
        if panel.runModal() == .OK {
            pickedURL = panel.url
        }
    }
}
```

You may need `import UniformTypeIdentifiers` for `.mpeg4Movie`.

- [ ] **Step 3: Wire the Export button in `EditorView`**

Modify `ClockWerk/Editor/EditorView.swift`. The title-bar HStack currently has a disabled `Export` button. Replace with:

```swift
@State private var showingExportSheet = false

// ... in body:
Button("Export") {
    showingExportSheet = true
}

// ... at the top level of the VStack chain (e.g., right after .frame(...)):
.sheet(isPresented: $showingExportSheet) {
    ExportSheet(viewModel: viewModel)
}
```

- [ ] **Step 4: Build + relaunch**

```bash
pkill -9 -f ClockWerk 2>/dev/null
while pgrep -f ClockWerk >/dev/null; do sleep 0.2; done
xcodegen generate
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -5
open -n ~/Library/Developer/Xcode/DerivedData/ClockWerk-ahjhzrvpsyvdfkfqaiomfjreqpkd/Build/Products/Debug/ClockWerk.app
```

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Editor/ExportSheet.swift ClockWerk/Editor/EditorView.swift ClockWerk/Editor/EditorViewModel.swift ClockWerk.xcodeproj/project.pbxproj
git commit -m "Task 4 (2.D): ExportSheet UI + wire Export button"
```

---

### Task 5: Manual QA + sign-off

**Files:**
- Create: `docs/superpowers/qa/2026-05-25-phase2d-manual-qa.md`

- [ ] **Step 1: Run a full manual loop**

1. Launch the app, record a 5-10 second clip
2. Editor opens; styling defaults apply
3. Drag trim handles to a 3-second window
4. Pick a Gradient background, adjust padding + corner radius
5. Click Export
6. Sheet appears in Idle state
7. Pick a resolution (1080p default), codec (H.264 default)
8. Click Choose location → pick a destination .mp4
9. Click Export
10. Progress bar advances from 0 to 100% over ~5-30 seconds (depends on hardware)
11. Done state shows; click Reveal in Finder
12. Open the .mp4 in QuickTime / VLC
13. Verify: video matches preview (gradient + padded video + corners + shadow); audio is mixed at the configured volumes; duration matches the trimmed range; no glitches

Edge cases:
- Cancel mid-export → partial file is deleted
- Export without picking a file → button stays disabled
- Recording with no mic.m4a or system.m4a → exports successfully with silent video (or only the available audio)

- [ ] **Step 2: Document results**

Create `docs/superpowers/qa/2026-05-25-phase2d-manual-qa.md`:

```markdown
# Phase 2.D Manual QA — 2026-05-25

## Idle state
- [ ] PASS — sheet opens on Export click
- [ ] PASS — Resolution / Codec / Bitrate pickers work
- [ ] PASS — NSSavePanel offers .mp4 default name
- [ ] PASS — Export button disabled until location chosen

## In progress
- [ ] PASS — progress bar reaches 100% smoothly
- [ ] PASS — Cancel mid-export deletes partial file

## Done
- [ ] PASS — Reveal in Finder opens correct folder
- [ ] PASS — Open opens the MP4 in QuickTime
- [ ] PASS — MP4 plays the trimmed range with styling intact
- [ ] PASS — Audio mixed at configured volumes
```

- [ ] **Step 3: Commit**

```bash
git add docs/superpowers/qa/2026-05-25-phase2d-manual-qa.md
git commit -m "Task 5 (2.D): Phase 2.D manual QA — export ships"
```

---

## Self-review

- **Spec coverage**: Task 1 = ExportSettings (§4.7). Task 2 = AudioExportMixer (§4.7). Task 3 = ExportPipeline (§4.7 + §5.6). Task 4 = ExportSheet (§4.5 ExportSheet) and the Export button wiring. Task 5 = QA.
- **Placeholders**: none.
- **Type consistency**: `ExportSettings` constructor matches usage in both ExportSheet and ExportPipeline. `ExportPipeline.ExportError` cases consistent. `viewModel.exportPhase` enum cases referenced consistently across ExportSheet + EditorViewModel.
- **Known fragility**: the video render loop uses `await MainActor.run { compositor.render(...) }` per frame which is a main-actor hop. Acceptable for offline export but slow. If perf is bad we can move the compositor to a background actor in a follow-up.
- **Out of scope** (not in 2.D): export presets per platform (Web / Social / etc.), background export running while the editor stays usable, ProRes / DNxHD / WebM, GIF.
