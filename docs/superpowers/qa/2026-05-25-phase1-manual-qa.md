# Phase 1 Manual QA — 2026-05-25

This matrix is the manual sign-off for the Phase 1 Capture MVP. Each row must be
verified against the built app (`ClockWerk.app`) before tagging `v0.1.0-phase1`.

## Pre-flight
- [ ] Build the app: `xcodegen generate && xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Release -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build`
- [ ] Locate `ClockWerk.app` in the build products directory and open it.
- [ ] On first launch: the Permissions sheet appears.
- [ ] Grant Screen Recording, Microphone, and (optionally) Accessibility.

## Capture matrix

| Item | Steps | Pass? | Notes |
|---|---|---|---|
| Built-in mic recording | Pick a display, default mic, record 10 s, stop. Verify `recording.mov` plays in QuickTime with audio. | | |
| USB mic recording | Plug a USB mic, pick it from the mic dropdown, record 10 s, stop. Verify audio. | | |
| Bluetooth mic recording | Pair a Bluetooth headset, pick it as input, record 10 s, stop. Note sample rate behavior. | | |
| Single-display capture | Use a single-display Mac, pick the display, record, stop. | | |
| Multi-display capture | Connect an external display, pick the non-main one, record, stop. | | |
| Window capture across spaces | Pick a window in space A, switch to space B during recording, switch back. | | |
| Window capture w/ fullscreen toggle | Pick a window, fullscreen it mid-recording, exit fullscreen, stop. | | |
| Recording during Zoom screen-share | Start a Zoom/Teams screen-share, then start ClockWerk recording. | | |
| Fresh user account permissions | Create a new macOS user, install + launch ClockWerk, walk through the permissions sheet. | | |
| 10-minute battery drain | Charge to 100%, unplug, record 10 minutes. Measure delta. Target < 8%. | | |

## Bundle integrity check

For one full recording from above, verify:
- [ ] Output is a `.screenstudio` package directory.
- [ ] Inside it: `recording.mov`, `cursor.jsonl`, `metadata.json` all present.
- [ ] `recording.mov` plays in QuickTime with video + at least one audio track.
- [ ] `metadata.json` parses; `duration_ms` matches actual recording length within ±200ms; `dropped_video_frames` is small (< 5% of expected frames).
- [ ] `cursor.jsonl` contains lines for both `.move` and `.click` events from movement during the recording.

## Hotkey & widget verification

- [ ] Floating recorder widget appears in upper-right when recording starts.
- [ ] Widget shows elapsed time updating roughly every 0.5s.
- [ ] Widget is NOT visible in the resulting recording (verified by playback).
- [ ] Stop hotkey (default ⌥⌘.) ends the recording from anywhere.
- [ ] Recents view updates with the new recording after stop.
- [ ] "Reveal" in the Recents row opens Finder with the bundle selected.

## Sign-off

When all rows are checked PASS (or have explained N/A notes):
```bash
git tag -a v0.1.0-phase1 -m "Phase 1: Capture MVP complete"
```
Do not tag if anything in the matrix is failing.
