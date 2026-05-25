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
        guard let block = active else {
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

        let zoom = 1.0 + (block.zoomLevel - 1.0) * p
        let cx = 0.5 + (block.focusPoint.x - 0.5) * p
        let cy = 0.5 + (block.focusPoint.y - 0.5) * p

        return ZoomState(zoom: zoom, focusPoint: CGPoint(x: cx, y: cy))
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
