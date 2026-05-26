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
        var minBlockDuration: Double
        var defaultZoomLevel: Double
        /// Fraction of the visible zoomed frame that acts as a "dead zone" around
        /// the marked anchor coordinate. Cursor wobble within this fraction does
        /// not move the camera. Crossing it commits a new anchor.
        var panDeadZoneRatio: Double
        /// Time constant (seconds) for the low-pass filter that drives focus
        /// toward the anchor. Larger = heavier, smoother camera.
        var followTau: Double

        static let `default` = Options(
            preLead: 0.2,
            postHold: 2.0,
            easeIn: 0.6,
            easeOut: 0.6,
            dedupWindow: 2.5,
            minBlockDuration: 0.5,
            defaultZoomLevel: 2.0,
            panDeadZoneRatio: 0.4,
            followTau: 0.15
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
        struct Move {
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
        let moves: [Move] = events.compactMap { event in
            if case .move(let x, let y, let t) = event {
                return Move(time: t, x: x, y: y)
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
            let clickTime = CMTime(seconds: click.time, preferredTimescale: timescale)

            if let prev = output.last {
                let timeSincePrev = click.time - CMTimeGetSeconds(prev.endTime)
                if timeSincePrev < options.dedupWindow {
                    var extended = prev
                    let newEnd = min(click.time + options.postHold, durationSec)
                    extended.endTime = CMTime(seconds: newEnd, preferredTimescale: timescale)

                    // Cursor-as-anchor follow camera with EMA smoothing. The focus
                    // directly chases the live cursor position through an EMA filter —
                    // no dead zone. At steady state the cursor sits at the visible
                    // centre of the zoomed frame. The EMA absorbs tiny wobbles so the
                    // camera stays smooth without drifting away from the cursor.
                    if let lastKey = extended.focusKeyframes.last {
                        let lastKeyTime = CMTimeGetSeconds(lastKey.time)
                        let lastKeyPx = CGPoint(
                            x: lastKey.point.x * videoSize.width,
                            y: lastKey.point.y * videoSize.height
                        )

                        var smoothedFocus = lastKeyPx
                        var lastEmittedFocus = lastKeyPx
                        var lastSampleTime = lastKeyTime

                        var samples: [(t: Double, x: Double, y: Double)] = moves
                            .filter { $0.time > lastKeyTime && $0.time < click.time }
                            .map { ($0.time, $0.x, $0.y) }
                        samples.append((click.time, click.x, click.y))

                        var emittedHold = false
                        for sample in samples {
                            // Cursor-as-anchor: target is the live cursor position. EMA
                            // filters tiny wobbles so the camera stays smooth; at
                            // steady state the cursor sits at the visible centre.
                            let targetX = sample.x
                            let targetY = sample.y

                            let dt = max(sample.t - lastSampleTime, 0.0)
                            let alpha = 1.0 - exp(-dt / max(options.followTau, 0.001))
                            smoothedFocus.x += alpha * (targetX - smoothedFocus.x)
                            smoothedFocus.y += alpha * (targetY - smoothedFocus.y)
                            lastSampleTime = sample.t

                            let movedX = abs(smoothedFocus.x - lastEmittedFocus.x)
                            let movedY = abs(smoothedFocus.y - lastEmittedFocus.y)
                            let isFinalSample = sample.t == click.time
                            if movedX >= 1.0 || movedY >= 1.0 || (isFinalSample && lastEmittedFocus != lastKeyPx) {
                                if !emittedHold {
                                    emittedHold = true
                                    if sample.t - lastKeyTime > 0.01 {
                                        let holdT = sample.t - 0.001
                                        let holdCMTime = CMTime(seconds: holdT, preferredTimescale: timescale)
                                        extended.focusKeyframes.append(FocusKeyframe(time: holdCMTime, point: lastKey.point))
                                    }
                                }
                                lastEmittedFocus = smoothedFocus
                                let kfTime = CMTime(seconds: sample.t, preferredTimescale: timescale)
                                let normalized = CGPoint(
                                    x: smoothedFocus.x / videoSize.width,
                                    y: smoothedFocus.y / videoSize.height
                                )
                                extended.focusKeyframes.append(FocusKeyframe(time: kfTime, point: normalized))
                            }
                        }
                    }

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
                focusKeyframes: [FocusKeyframe(time: clickTime, point: clickFocus)],
                source: .auto
            )
            output.append(block)
        }

        return output.filter { block in
            CMTimeGetSeconds(block.endTime) - CMTimeGetSeconds(block.startTime) >= options.minBlockDuration
        }
    }
}
