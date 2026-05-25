# Phase 2.B Manual QA — 2026-05-25

## Editor opens on stop
- [x] PASS — editor window appears after recording stops

## Default rendering
- [x] PASS — Cool Indigo gradient background visible
- [x] PASS — video rect visible, centered, with corner radius
- [x] PASS — drop shadow visible around video rect
- [x] PASS — 16:9 canvas regardless of source aspect
- [x] PASS — video right-side-up (after Shaders.metal Y-flip fix in commit 45afb54)

## Bugs found + fixed during QA
1. **Invisible video** (commit `d673051`): `VideoFrameSource` used the input `CMTime`'s timescale when building the half-second seek window. The default Project's `trim.inTime` was `CMTime.zero` (timescale=1), causing `CMTime(seconds: 0.5, preferredTimescale: 1)` to round to 0 seconds — the window collapsed and no frames were returned. Fixed by normalizing to timescale 600 in both `VideoFrameSource` and `BundleReader.defaultProject`.
2. **Upside-down video** (commit `45afb54`): `video_fragment.metal` did `1.0 - in.uv.y` which converted Y-down screen coordinates to Y-up, inverting the texture sampling. Removed the flip.

## Sign-off
Phase 2.B preview pipeline working end-to-end. Inspector controls + timeline + export deferred to plans 2.C and 2.D.
