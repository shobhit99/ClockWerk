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

        let progress: Double
        if elapsed < easeInSec && easeInSec > 0 {
            let t = elapsed / easeInSec
            progress = easeInOutCubic(t)
        } else if timeFromEnd < easeOutSec && easeOutSec > 0 {
            let t = timeFromEnd / easeOutSec
            progress = easeInOutCubic(t)
        } else {
            progress = 1.0
        }

        let p = progress.isFinite ? min(max(progress, 0), 1) : 0

        // Compute basePoint: the focus we'd use at full zoom (p=1).
        // During ease-in: target the first keyframe.
        // During hold: pan between keyframes by time.
        // During ease-out: target the last keyframe.
        let basePoint: CGPoint
        if elapsed < easeInSec && easeInSec > 0 {
            basePoint = block.focusKeyframes.first!.point
        } else if timeFromEnd < easeOutSec && easeOutSec > 0 {
            basePoint = block.focusKeyframes.last!.point
        } else {
            basePoint = panFocus(at: time, keyframes: block.focusKeyframes)
        }

        let zoom = 1.0 + (block.zoomLevel - 1.0) * p
        let cx = 0.5 + (basePoint.x - 0.5) * p
        let cy = 0.5 + (basePoint.y - 0.5) * p

        return ZoomState(zoom: zoom, focusPoint: CGPoint(x: cx, y: cy))
    }

    /// Pan between consecutive keyframes, with eased segments.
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
                let t = segDur > 0 ? segElapsed / segDur : 0
                let eased = easeInOutCubic(t)
                return CGPoint(
                    x: a.point.x + (b.point.x - a.point.x) * eased,
                    y: a.point.y + (b.point.y - a.point.y) * eased
                )
            }
        }
        return keyframes.last!.point
    }

    private static func easeInOutCubic(_ t: Double) -> Double {
        if t < 0.5 {
            return 4 * t * t * t
        } else {
            let u = -2 * t + 2
            return 1 - (u * u * u) / 2
        }
    }
}
