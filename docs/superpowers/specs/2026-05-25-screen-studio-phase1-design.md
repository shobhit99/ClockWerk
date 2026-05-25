# Screen Studio (Swift / macOS) — Phase 1: Capture MVP

**Status:** Draft — pending user review
**Date:** 2026-05-25
**Author:** shobhit99 (with claude)
**Phase:** 1 of 10 (capture MVP)

---

## 1. Context

This project is a from-scratch Swift reimplementation of Screen Studio for macOS. The full feature surface (16 subsystems: capture, project model, zoom, cursor, timeline editor, look & feel, camera overlay, audio processing, captions, animations, presets, render pipeline, export, app infrastructure, macOS integration) is too large for a single spec. It has been decomposed into a phased roadmap; this document specifies **Phase 1 only**.

### Roadmap (north star)

| Phase | Deliverable |
|---|---|
| **1** | **Capture MVP** — display + window capture, mic + system audio, cursor metadata, `.screenstudio` bundle on disk. **This document.** |
| 1.5 | Area / region capture |
| 2 | Project model UI, recent recordings, bundle reader |
| 3 | Metal compositor + preview player + trim/cut + MP4 export |
| 4 | Zoom system (auto/manual/instant) |
| 5 | Cursor rendering + smoothing |
| 6 | Webcam overlay |
| 7 | Audio processing (denoise, normalize, ducking) |
| 8 | Captions + on-device transcription |
| 9 | Presets, polish, licensing |
| 10 | iOS device capture + device frames |

Phase 1 produces a recording engine that saves structured, non-destructive recordings. No editor, no preview, no export beyond "open the raw `.mov` in QuickTime."

---

## 2. Phase 1 scope (locked-in decisions)

| Decision | Choice | Notes |
|---|---|---|
| macOS floor | **14.2+** (Sonoma) | Unlocks per-app audio capture via `SCContentFilter` `excludingApplications`. |
| Capture sources | **Display + Window** | No area capture (Phase 1.5). No iOS (Phase 10). |
| Audio sources | **Mic + System Audio (excluding self)** | Per-app audio picker UI deferred to a later phase. |
| Cursor metadata | **Position + clicks** | No keystroke capture in Phase 1 (Input Monitoring permission deferred until keyboard overlay ships in Phase 8). |
| UI shell | **SwiftUI + AppKit hybrid** | SwiftUI for ordinary views; AppKit (`NSPanel`, `NSWindow`) for floating recorder widget and full-screen countdown overlay. |
| Storage format | **`.screenstudio` bundle** (package directory) from day 1 | UTI declared in `Info.plist`. Phase 2 adds editing-layer files inside the same bundle without breaking Phase 1 recordings. |
| Recording controls | **Stop-only floating widget, 3s countdown, 1 global hotkey (stop)** | No pause/resume (defer — `AVAssetWriter` pause is fiddly). No file-size estimate during recording (defer). |
| Source code architecture | **Actor-based per-source, central `RecordingSession` coordinator** | See §4. |

### Explicit non-goals for Phase 1

- No editor, no timeline, no compositor, no preview.
- No export pipeline. Recordings are stored as multi-track `.mov` inside a bundle; users can open them in QuickTime.
- No webcam capture. (Permission still requested at first launch to amortize TCC prompts.)
- No keystroke capture.
- No area / region capture.
- No iOS device capture.
- No pause/resume.
- No crash recovery (mid-recording crashes lose the recording).
- No remote crash reporting.

---

## 3. Architecture

```
┌──────────────────────────────────────────────────────────────────┐
│ App (SwiftUI shell + AppKit panels)                              │
│  ┌───────────────┐  ┌───────────────┐  ┌──────────────────────┐  │
│  │ SourcePicker  │  │ Countdown     │  │ Recorder widget      │  │
│  │ (SwiftUI)     │  │ (SwiftUI)     │  │ (NSPanel, non-cap.)  │  │
│  └──────┬────────┘  └───────┬───────┘  └──────────┬───────────┘  │
│         ▼                   ▼                     ▼              │
│  ┌────────────────────────────────────────────────────────────┐  │
│  │ RecordingSession (actor)                                   │  │
│  │   wires sources → writer; owns shared CMClock;             │  │
│  │   lifecycle: idle → ready → counting → recording →         │  │
│  │              finalizing → idle                             │  │
│  └────┬───────────┬───────────────┬──────────────┬────────────┘  │
│       ▼           ▼               ▼              ▼               │
│  ┌──────────────────────────┐  ┌──────────┐  ┌─────────────┐     │
│  │ ScreenCaptureSource      │  │ Mic      │  │ Cursor      │     │
│  │  (one SCStream:          │  │ Capture  │  │ Capture     │     │
│  │   .screen + .audio       │  │ Source   │  │ Source      │     │
│  │   outputs, excludes self)│  │(AVCapt.) │  │(CGEventTap) │     │
│  └────────────┬─────────────┘  └────┬─────┘  └──────┬──────┘     │
│               │                     │               │            │
│   video / sysAudio                  mic           cursor         │
│               │                     │               │            │
│               ▼                     ▼               ▼            │
│  ┌────────────────────────────────────────────────────────────┐  │
│  │ BundleWriter (actor)                                       │  │
│  │   single AVAssetWriter with 3 inputs:                      │  │
│  │     video, mic, system audio                               │  │
│  │   plus FileHandle for cursor.jsonl (append-only),          │  │
│  │   plus metadata.json on finalize                           │  │
│  └────────────────────────────────────────────────────────────┘  │
│                                                                  │
│  ┌────────────────────────────────────────────────────────────┐  │
│  │ PermissionsCoordinator (singleton)                         │  │
│  │   Screen Recording, Microphone, Accessibility              │  │
│  │   (Camera prompted now to amortize TCC prompts even        │  │
│  │    though not used until Phase 6)                          │  │
│  └────────────────────────────────────────────────────────────┘  │
│  ┌────────────────────────────────────────────────────────────┐  │
│  │ HotkeyManager (Carbon RegisterEventHotKey)                 │  │
│  │   global stop hotkey, default ⌥⌘. (configurable)           │  │
│  └────────────────────────────────────────────────────────────┘  │
└──────────────────────────────────────────────────────────────────┘
```

### Architectural principles

1. **`RecordingSession` is the only entity that knows about all sources.** UI talks to it; sources don't talk to each other.
2. **One shared `CMClock` (host time)** stamps every sample. AV sync is solved once in the writer, not per source.
3. **`CaptureSource` protocol** is the seam every future source (area, iOS, webcam) implements without touching `RecordingSession`.
4. **`BundleWriter` is the only entity that touches disk.** Sources never write files.
5. **Cursor data bypasses `AVAssetWriter`.** It goes to its own JSON-lines file — frequency (120 Hz position samples) decoupled from video frame rate.

---

## 4. Components

### 4.1 `CaptureSource` protocol

```swift
protocol CaptureSource: Actor {
    func prepare() async throws        // permission check, device open
    func start(at hostTime: CMTime) async throws
    func stop() async                  // flush + close
}
```

The protocol intentionally does **not** include an `associatedtype Sample`. Each concrete source exposes its own typed `AsyncStream`s that `RecordingSession` reads directly. This is because `ScreenCaptureSource` produces two streams (video + system audio), and forcing a single sample type would either flatten the type safety or split the source into two when it's logically one OS resource.

### 4.2 `ScreenCaptureSource`

- One `SCStream`. `SCContentFilter` is built either from a chosen `SCDisplay` or a chosen `SCWindow` per the user's source pick.
- `SCContentFilter` is initialized with `excludingApplications: [Bundle.main.bundleIdentifier!]`. This excludes our own app from **both** video and audio — the recorder widget won't appear on screen and our click sounds (Phase 9) won't loop into the recording.
- `SCStreamConfiguration.capturesAudio = true`. Two `SCStreamOutput` handlers registered: one for `.screen` (video), one for `.audio` (system audio).
- Exposes two `AsyncStream<CMSampleBuffer>`: `videoSamples` and `systemAudioSamples`.
- Output queue: dedicated `DispatchQueue(label: "capture.screen")`.
- For window capture: observes `kCGNotificationWindowMoved` and rebuilds the `SCContentFilter` if the window moves between displays.

### 4.3 `MicCaptureSource`

- Constructor takes an `AVCaptureDevice` (the device chosen in `SourcePickerView`; defaults to `AVCaptureDevice.default(for: .audio)` if the picker hasn't been opened).
- `AVCaptureSession` with one `AVCaptureDeviceInput` for that device and one `AVCaptureAudioDataOutput`.
- **Critical:** `session.synchronizationClock = CMClockGetHostTimeClock()` is set explicitly. Without this, AV/SC clock drift causes out-of-sync audio after ~30 seconds.
- Native sample rate (typically 48 kHz). No resampling in Phase 1.
- Exposes `AsyncStream<CMSampleBuffer>` of audio.

### 4.4 `CursorCaptureSource`

- `CGEventTap` at `.cgSessionEventTap` listening for `.mouseMoved`, `.leftMouseDown`, `.leftMouseUp`, `.rightMouseDown`, `.rightMouseUp`, `.otherMouseDown`, `.otherMouseUp`.
- Runs on a dedicated background thread (not the main runloop).
- Each event is rewritten to a `CursorEvent` enum value (`.move(x, y, t)` / `.click(button, x, y, t)`) with `t = CMClockGetTime(hostClock)`.
- Exposes `AsyncStream<CursorEvent>`.
- Position sampling: deduplicated at 120 Hz max to avoid hot-loop traffic during fast cursor movement.

### 4.5 `RecordingSession` (actor)

State machine:

```
idle ─prepare()─▶ ready ─start()─▶ countingDown(3,2,1) ─▶ recording
                    │                                       │
                    │                                       │
                    ▼                                       ▼
                  error                                  stop()
                                                            │
                                                            ▼
                                                       finalizing ─▶ idle
```

State is exposed as `AsyncStream<State>` for UI binding.

Holds:
- Concrete references to `ScreenCaptureSource`, `MicCaptureSource`, `CursorCaptureSource` (not `[any CaptureSource]`)
- A shared `CMClock` (host time clock)
- A `BundleWriter`

Lifecycle:
- `prepare()` calls each source's `prepare()` concurrently with `async let`. Permission checks run inside each source's `prepare()`.
- `start()` captures the session anchor with `CMClockGetTime(clock)`, calls `BundleWriter.startSession(atSourceTime:)`, then calls `start(at:)` on each source with the same anchor.
- A consumer `Task` is spawned per source stream: `for await frame in screen.videoSamples { await writer.append(video: frame) }` (and similar for the others).
- `stop()` calls `stop()` on each source concurrently, waits for the per-source consumer tasks to drain naturally (streams `finish()` on source stop), then calls `bundleWriter.finalize()`.

### 4.6 `BundleWriter` (actor)

Constructor takes the bundle URL.

Owns:
- One `AVAssetWriter` writing to `<bundle>/recording.mov` (file type `.mov`).
- Three `AVAssetWriterInput`s: video (H.264, configured via `outputSettings`), mic (AAC), system audio (AAC).
- One `FileHandle` to `<bundle>/cursor.jsonl` (append-only, opened with `O_APPEND`).
- Internal drop counters: `droppedVideoFrames`, `droppedMicBuffers`, `droppedSystemAudioBuffers`.

Methods:
- `startSession(atSourceTime: CMTime)` — calls `AVAssetWriter.startWriting()` then `startSession(atSourceTime:)`.
- `append(video: CMSampleBuffer)` / `append(mic:)` / `append(systemAudio:)` — each checks `input.isReadyForMoreMediaData`; drops with counter increment if false. Never blocks.
- `append(cursor: CursorEvent)` — JSON-encodes the event and writes a single line with trailing `\n` to the file handle. No back-pressure (these are tiny).
- `finalize() async throws -> URL` — calls `markAsFinished()` on each input, awaits `AVAssetWriter.finishWriting()`, closes the file handle, writes `metadata.json`. Returns the bundle URL.

For testability, `BundleWriter` depends on a `MovieWriter` protocol (not `AVAssetWriter` directly). Real implementation wraps `AVAssetWriter`; fake implementation records the sequence of appends + finalize for assertion. This is the only abstraction-for-testability the spec introduces.

### 4.7 Bundle layout (`.screenstudio` package)

```
MyRecording.screenstudio/
├── recording.mov          # multi-track: [0]=video, [1]=mic, [2]=systemAudio
├── cursor.jsonl           # newline-delimited; one CursorEvent per line
└── metadata.json          # see §4.8
```

UTI declared in `Info.plist` as `com.shobhit.clockwerk.screenstudio` with the package bit set. Conforms to `public.composite-content` so Finder treats it as a single document.

### 4.8 `metadata.json` schema

```json
{
  "schema_version": 1,
  "app_version": "0.1.0",
  "created_at": "2026-05-25T06:22:09Z",
  "duration_ms": 12450,
  "source_info": {
    "kind": "display",
    "display_id": 12345,
    "display_name": "Built-in Retina Display"
  },
  "video": {
    "width": 2880,
    "height": 1800,
    "fps": 60,
    "codec": "h264",
    "color_space": "Display P3"
  },
  "audio": {
    "mic_device_uid": "BuiltInMicrophoneDevice",
    "sample_rate_hz": 48000,
    "channel_count": 1
  },
  "diagnostics": {
    "dropped_video_frames": 0,
    "dropped_mic_buffers": 0,
    "dropped_system_audio_buffers": 0,
    "mic_disconnected_at_ms": null,
    "cursor_tap_disabled_count": 0
  }
}
```

`schema_version: 1` is checked by Phase 2's reader; unknown future versions are gracefully rejected.

### 4.9 `PermissionsCoordinator`

- Single source of truth for TCC state.
- Permissions in Phase 1: Screen Recording (required), Microphone (required), Accessibility (required for cursor capture, but recording proceeds without cursor track if denied), Camera (requested at first launch but unused — amortizes future prompts).
- Caches results. Recomputes on `NSApplication.didBecomeActiveNotification` (user may have just granted in System Settings).
- First-launch SwiftUI sheet shows a checklist with "Open System Settings" deep links.

### 4.10 `HotkeyManager`

- Wraps Carbon `RegisterEventHotKey`.
- One global hotkey in Phase 1: **stop recording**. Default `⌥⌘.`. Stored in `UserDefaults` for configurability (UI to change it lands in Phase 9).
- No-op when `RecordingSession.state` is not `.recording`.

### 4.11 UI shell

- `SourcePickerView` (SwiftUI) — lists `SCShareableContent.displays` and `.windows`, plus available mic devices via `AVCaptureDevice.DiscoverySession`. Produces a `RecordingConfig` value.
- `CountdownOverlay` (SwiftUI in a non-activating full-screen `NSWindow`) — 3-2-1, click-through, dismissed when `recording` state is entered.
- `RecorderPanel` (`NSPanel` subclass): `.nonactivatingPanel`, `level = .statusBar + 1`, `collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]`, `sharingType = .none` (excluded from capture). Contents: elapsed-time label + stop button, hosted via `NSHostingView`.
- `RecentRecordingsView` (SwiftUI) — reads recent bundle URLs from a `UserDefaults`-backed `RecentItemsStore`. Selecting an item reveals it in Finder (Phase 1 has no in-app preview).

---

## 5. Data flow

### 5.1 Recording lifecycle

```
idle ──prepare()──▶ ready ──start()──▶ countingDown(3,2,1) ──▶ recording ──stop()──▶ finalizing ──▶ idle
                       │                                             │
                       └──── error / cancel ─────────────────────────┘
```

All transitions are actor-isolated on `RecordingSession`. UI observes via the published state stream.

### 5.2 Sample flow at steady state

Per-source `Task`s in `RecordingSession.run()` consume each source's `AsyncStream` and forward to `BundleWriter`:

```swift
async let v: Void = {
    for await frame in screen.videoSamples { await writer.append(video: frame) }
}()
async let s: Void = {
    for await buf in screen.systemAudioSamples { await writer.append(systemAudio: buf) }
}()
async let m: Void = {
    for await buf in mic.samples { await writer.append(mic: buf) }
}()
async let c: Void = {
    for await ev in cursor.events { await writer.append(cursor: ev) }
}()
_ = await (v, s, m, c)
```

### 5.3 Clock and synchronization

- `RecordingSession` captures a single host-clock `CMTime` at `start()`. This is the session anchor.
- `ScreenCaptureKit` already stamps samples with the host clock.
- `AVCaptureSession.synchronizationClock = CMClockGetHostTimeClock()` is set on the mic source — load-bearing for AV sync.
- `CursorCaptureSource` reads `CMClockGetTime(hostClock)` per event.
- `BundleWriter.startSession(atSourceTime:)` is called once with the anchor; all subsequent appends use absolute host-clock timestamps; the writer normalizes to zero-based movie time on finalize.

### 5.4 Back-pressure

- Each `AVAssetWriterInput` is checked for `isReadyForMoreMediaData` before each append. If not ready, the sample is **dropped** and a per-input counter is incremented. The append never blocks the source task.
- This is the right default for screen recorders. The alternative (buffering) is what causes the "memory exploded during recording" failure mode.
- Cursor events have no back-pressure (file appends are cheap; 120 Hz × tens of bytes is trivial).

### 5.5 Finalization

1. UI signals stop (hotkey, button, or panel close).
2. `RecordingSession.stop()` calls each source's `stop()` concurrently.
3. Each source flushes its underlying stream and `finish()`es its `AsyncStream`.
4. Per-source consumer `Task`s drain naturally as streams close.
5. `BundleWriter.finalize()` calls `markAsFinished()` on each input, awaits `AVAssetWriter.finishWriting()`, closes the cursor `FileHandle`, writes `metadata.json` with final duration and diagnostics.
6. State transitions to `idle`. Bundle URL is returned for the UI to add to recents.

### 5.6 Crash recovery

- `AVAssetWriter` doesn't produce a playable file until `finishWriting()` succeeds. Mid-recording crash ⇒ corrupt `recording.mov`.
- `cursor.jsonl` is durable up to the last flushed event (newline-delimited, append-only).
- Phase 1 makes no attempt to recover crashed recordings. Bundles with missing `metadata.json` are surfaced as "corrupt" in Recents with a Delete action.

---

## 6. Error handling

### 6.1 Error classes

| Class | Examples | Strategy |
|---|---|---|
| **Pre-flight** | TCC permission denied, no audio device | Block at UI; never enter `recording` state. |
| **Fatal mid-recording** | `AVAssetWriter.status == .failed` (disk full), `SCStream` dies, target window closes | Stop recording, attempt graceful finalize, surface error with partial bundle URL. |
| **Degraded mid-recording** | Dropped frames (back-pressure), brief stream stall | Count + log in `metadata.json`; don't interrupt the user. |
| **Source-local** | Mic device disconnects (Bluetooth headset), cursor tap killed | Disable that source for rest of recording; keep others running; note in `metadata.json`. |

### 6.2 Specific failure modes

- **Screen Recording denied** — `CGPreflightScreenCaptureAccess()` at `prepare()`. UI shows a sheet with deep link to `x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture`.
- **`SCStream` `didStopWithError`** — delegate callback maps to `CaptureError.streamFailed(reason)`, session transitions to `finalizing` with the error attached. Partial recording is preserved.
- **`AVAssetWriter` failed** — inspected after appends. Disk full surfaces a specific user-facing message.
- **Mic disappears mid-recording** — `AVCaptureSessionRuntimeError`. Mic source marked failed; mic input `markAsFinished()`. Video + system audio continue. `metadata.json` records `mic_disconnected_at_ms`.
- **`CGEventTap` `.tapDisabledByTimeout`** — re-enable with `CGEvent.tapEnable(_:, enable: true)`. If killed twice in one session, give up on cursor capture for the rest and log.
- **Window capture target closes** — fatal in Phase 1. Stop and finalize. (Phase 2+ may add "auto-stop and offer to continue with display capture.")
- **Concurrent `start()`** — `RecordingSession.start()` throws `CaptureError.busy` if state isn't `idle`. UI disables the record button while not in `idle`.
- **App quit during recording** — `NSApplicationDelegate.applicationShouldTerminate` shows a confirmation. Default action: "Stop and Save."

### 6.3 User-facing error surface

- One non-modal notification per fatal error (`UNUserNotificationCenter`), with "Reveal in Finder" action attached to the partial bundle.
- No modals interrupting other work.
- Recents view shows a corruption indicator for bundles with missing/incomplete `metadata.json`.

### 6.4 Logging

- `os.Logger` subsystem `com.shobhit.clockwerk.capture`, categories: `screen`, `mic`, `cursor`, `writer`, `session`.
- Per-recording diagnostics live in `metadata.json` — survives the bundle, attachable to support tickets.
- No remote crash reporting in Phase 1.

### 6.5 Permissions failure recovery (first-launch flow)

`PermissionsCoordinator` shows a SwiftUI sheet at app start (and any time required permissions are missing). Checklist rows for Screen Recording (required), Microphone (required for audio recording), Accessibility (required for cursor track, recording falls back without cursor data if denied), Camera (deferred utility, requested now). Each row opens the right System Settings deep link; `didBecomeActive` re-checks live.

---

## 7. Testing strategy

### 7.1 Layer 1 — Unit tests (XCTest; fast; every commit)

- **`RecordingSession` state machine** — drive transitions against `MockCaptureSource` and `MockMovieWriter`. Assert state sequence, error propagation, `stop()` called on every source even if one throws.
- **`BundleWriter` JSON layout** — fixture stream of samples + events; assert exact `metadata.json` and `cursor.jsonl` bytes.
- **`CursorEvent` JSONL round-trip** — encode/decode, malformed-line tolerance.
- **`RecentItemsStore`** — `UserDefaults` round-trip, dedup, missing-URL pruning.
- **`PermissionsCoordinator` decision logic** — given a synthetic state, what does the UI show? No real TCC calls in unit tests.

Coverage target: 80%+ on `RecordingSession`, `BundleWriter` JSON paths, `PermissionsCoordinator`.

### 7.2 Layer 2 — Integration tests (XCTest; slower; not on every commit)

Run locally and on a CI Mac runner with permissions pre-granted. Triggered on PRs that touch capture code.

- **End-to-end 2-second recording** — finalize bundle; assert `recording.mov` is playable; check track count + duration.
- **AV sync sanity** — record 5s with a known 1 kHz tone played to system audio; parse the MOV; FFT the audio track; assert peak frequency and that first audio PTS is within ±1 frame of first video PTS.
- **Drop-on-backpressure** — inject a slow writer; record 5s; assert non-zero drop counter and that the bundle is still playable.
- **Source-local failure** — kill the mic device mid-recording; assert video continues, bundle finalizes, `metadata.json` records `mic_disconnected_at_ms`.

### 7.3 Layer 3 — Manual QA matrix (per-release checklist)

- Built-in / USB / Bluetooth mic
- Single + multi-display
- Window capture across spaces and full-screen toggles
- Recording while Zoom/Teams screen-share is active
- Fresh user account permission flow (no prior TCC entries)
- Battery: <8% drain per 10 minutes of recording

### 7.4 What we deliberately don't test in Phase 1

- Compositor output (none exists yet)
- Cursor rendering (none exists yet)
- Phase 2 bundle fields (`edits.json`, `preset.json`) — the Phase 1 reader explicitly ignores unknown files

### 7.5 Test seams

Only two OS-resource types are wrapped behind protocols for testability:

- `MovieWriter` (wraps `AVAssetWriter`) — fake records append/finalize sequence.
- `MouseEventTap` (wraps `CGEventTap`) — fake feeds scripted event fixtures.

`SCStream`, `AVCaptureSession`, TCC APIs are **not** wrapped. Their behavior is validated only by integration tests.

---

## 8. Risks and open questions

### 8.1 Known risks

| Risk | Likelihood | Impact | Mitigation |
|---|---|---|---|
| AV sync drift despite `synchronizationClock` setup | Medium | High | Layer 2 integration test catches this with a tone-FFT check. |
| `SCStream` + `AVCaptureSession` interaction quirks on specific Mac models (M1 vs M3 vs Intel) | Medium | Medium | Manual QA matrix per release. |
| Disk fills during long recording | Low | Medium | Surface disk-full error clearly with partial bundle preserved. |
| `CGEventTap` permission UX confusion | High | Low | Cursor capture is optional in Phase 1 — recording proceeds without it if denied. |
| Bundle UTI registration not working on all macOS 14.2+ minor versions | Low | High | Verify on macOS 14.2 release + latest. |

### 8.2 Open questions (resolvable during implementation, not blockers)

- Default video codec config: H.264 main profile vs HEVC. Decision deferred to implementation — H.264 is the safer default for Phase 1; HEVC saves disk but adds export-side complexity later.
- Video bitrate target. Likely 12–16 Mbps at 1080p60 / 30–40 Mbps at 4K60. Tune during integration testing.
- Default global stop hotkey. Currently proposed `⌥⌘.`. Verify it doesn't collide with common macOS shortcuts.
- Whether to write `cursor.jsonl` with `fsync` per line or rely on the OS page cache. `fsync` per line is durable but I/O-heavy at 120 Hz. Default: no `fsync`; rely on graceful `stop()` to flush.

---

## 9. Out of scope (explicit reminders)

These are listed in §2 but worth repeating as a single block — anything below is a Phase 1.5+ concern and **must not** be added during Phase 1 implementation without re-opening this spec:

- Area / region capture
- iOS device capture
- Webcam capture and overlay
- Keyboard event capture / shortcut overlay
- Pause / resume during recording
- Editor (timeline, trim, cut, zoom, cursor smoothing, etc.)
- Compositor or preview player
- Export beyond "open the `.mov`"
- Audio processing (denoise, normalize, ducking)
- Captions / transcription
- Presets
- Background music
- Crash recovery for mid-recording crashes
- License key activation
