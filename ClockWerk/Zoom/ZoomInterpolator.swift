import Foundation
import CoreMedia
import CoreGraphics

struct ZoomState: Equatable, Sendable {
    var zoom: Double = 1.0
    var focusPoint: CGPoint = CGPoint(x: 0.5, y: 0.5)
}

enum ZoomInterpolator {

    static func state(at time: CMTime, blocks: [ZoomBlock]) -> ZoomState {
        let active = blocks
            .filter { block in time >= block.startTime && time <= block.endTime }
            .max { lhs, rhs in lhs.startTime < rhs.startTime }
        guard let block = active, !block.focusKeyframes.isEmpty else {
            return ZoomState()
        }

        let blockDuration = CMTimeGetSeconds(CMTimeSubtract(block.endTime, block.startTime))
        var easeInSec = CMTimeGetSeconds(block.easeInDuration)
        var easeOutSec = CMTimeGetSeconds(block.easeOutDuration)

        if easeInSec + easeOutSec > blockDuration {
            let totalEase = easeInSec + easeOutSec
            let factor = blockDuration / totalEase
            easeInSec *= factor
            easeOutSec *= factor
        }

        let elapsed = CMTimeGetSeconds(CMTimeSubtract(time, block.startTime))
        let timeFromEnd = CMTimeGetSeconds(CMTimeSubtract(block.endTime, time))

        // Zoom curves are "ease-out" shape — fast at the start of the transition,
        // slow at the end. For zoom-in, progress climbs quickly toward 1.0 then
        // settles. For zoom-out, progress drops quickly from 1.0 then approaches 0
        // gradually. This is the After Effects "ease out" bezier feel.
        let progress: Double
        if elapsed < easeInSec && easeInSec > 0 {
            let t = elapsed / easeInSec
            progress = easeOutCubic(t)
        } else if timeFromEnd < easeOutSec && easeOutSec > 0 {
            let t = timeFromEnd / easeOutSec
            progress = t * t * t // fast at start of zoom-out, slow at end
        } else {
            progress = 1.0
        }

        let p = progress.isFinite ? min(max(progress, 0), 1) : 0

        // basePoint = the focus we'd use at full zoom (p=1). It always reflects the
        // cursor-tracked position from the keyframes — even during ease-in/out. The
        // visible focus is then `0.5 + (basePoint - 0.5) * p`, so as zoom-in animates
        // (p climbing 0→1), the camera glides from center toward the live cursor
        // position, landing already-anchored on the cursor when zoom-in finishes.
        let basePoint = panFocus(at: time, keyframes: block.focusKeyframes)

        let zoom = 1.0 + (block.zoomLevel - 1.0) * p
        // Focus lives at the click/cursor position throughout — the zoom punches
        // straight in. (Previously we lerped from screen-center toward basePoint
        // as zoom grew, which made the camera drift in from the middle of the
        // frame even when the target was in a corner.) At zoom=1 the focus value
        // has no visible effect anyway, so this only changes behaviour during the
        // zoom transition: now the click stays put, the rest of the screen
        // recedes around it.
        return ZoomState(zoom: zoom, focusPoint: basePoint)
    }

    /// Pan between consecutive keyframes, with linear interpolation.
    private static func panFocus(at time: CMTime, keyframes: [FocusKeyframe]) -> CGPoint {
        guard let first = keyframes.first else { return CGPoint(x: 0.5, y: 0.5) }
        if keyframes.count == 1 { return first.point }
        if time <= first.time { return first.point }
        if time >= keyframes.last!.time { return keyframes.last!.point }

        for i in 0..<(keyframes.count - 1) {
            let a = keyframes[i]
            let b = keyframes[i + 1]
            if time >= a.time && time <= b.time {
                let segDur = CMTimeGetSeconds(CMTimeSubtract(b.time, a.time))
                let segElapsed = CMTimeGetSeconds(CMTimeSubtract(time, a.time))
                // Linear between keyframes: they're dense samples (~120Hz) of an
                // already-smooth EMA trajectory, so per-segment cubic ease would
                // re-shape the samples into stop-start velocity (peak at every
                // keyframe, zero at every endpoint). Linear interpolation reads
                // them as the smooth curve they actually are. The OVERALL zoom-in
                // and zoom-out shape still uses easeOutCubic — that lives on the
                // `progress` variable in state(at:blocks:), where it belongs.
                let t = segDur > 0 ? segElapsed / segDur : 0
                return CGPoint(
                    x: a.point.x + (b.point.x - a.point.x) * t,
                    y: a.point.y + (b.point.y - a.point.y) * t
                )
            }
        }
        return keyframes.last!.point
    }

    private static func easeOutCubic(_ t: Double) -> Double {
        let u = 1 - t
        return 1 - u * u * u
    }
}
