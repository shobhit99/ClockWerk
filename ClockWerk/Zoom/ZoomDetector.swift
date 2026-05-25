import Foundation
import CoreMedia
import CoreGraphics

enum ZoomDetector {

    struct Options: Sendable {
        var preLead: Double
        var postHold: Double
        var easeIn: Double
        var easeOut: Double
        var dedupWindow: Double
        var dedupPixelRadius: Double
        var minBlockDuration: Double
        var defaultZoomLevel: Double

        static let `default` = Options(
            preLead: 0.2,
            postHold: 2.0,
            easeIn: 0.4,
            easeOut: 0.6,
            dedupWindow: 1.5,
            dedupPixelRadius: 80,
            minBlockDuration: 0.5,
            defaultZoomLevel: 2.0
        )
    }

    /// Scan cursor events for click clusters and produce zoom blocks.
    /// Pure function — deterministic.
    static func detect(
        events: [CursorEvent],
        recordingDuration: CMTime,
        videoSize: CGSize,
        options: Options = .default
    ) -> [ZoomBlock] {
        let timescale: CMTimeScale = 600
        let durationSec = CMTimeGetSeconds(recordingDuration)

        struct Click {
            let time: Double
            let x: Double
            let y: Double
        }
        let clicks: [Click] = events.compactMap { event in
            if case .click(_, let x, let y, let t, let phase) = event, phase == .down {
                return Click(time: t, x: x, y: y)
            }
            return nil
        }
        guard !clicks.isEmpty else { return [] }

        var output: [ZoomBlock] = []

        for click in clicks {
            let clickFocus = CGPoint(
                x: click.x / max(videoSize.width, 1),
                y: click.y / max(videoSize.height, 1)
            )

            if let prev = output.last {
                let timeSincePrev = click.time - CMTimeGetSeconds(prev.endTime)
                let pixelDist = hypot(
                    (clickFocus.x - prev.focusPoint.x) * videoSize.width,
                    (clickFocus.y - prev.focusPoint.y) * videoSize.height
                )
                if timeSincePrev < options.dedupWindow && pixelDist < options.dedupPixelRadius {
                    var extended = prev
                    let newEnd = min(click.time + options.postHold, durationSec)
                    extended.endTime = CMTime(seconds: newEnd, preferredTimescale: timescale)
                    output[output.count - 1] = extended
                    continue
                }
            }

            let start = max(click.time - options.preLead, 0)
            let end = min(click.time + options.postHold, durationSec)
            let block = ZoomBlock(
                id: UUID(),
                startTime: CMTime(seconds: start, preferredTimescale: timescale),
                endTime: CMTime(seconds: end, preferredTimescale: timescale),
                easeInDuration: CMTime(seconds: options.easeIn, preferredTimescale: timescale),
                easeOutDuration: CMTime(seconds: options.easeOut, preferredTimescale: timescale),
                zoomLevel: options.defaultZoomLevel,
                focusPoint: clickFocus,
                source: .auto
            )
            output.append(block)
        }

        return output.filter { block in
            CMTimeGetSeconds(block.endTime) - CMTimeGetSeconds(block.startTime) >= options.minBlockDuration
        }
    }
}
