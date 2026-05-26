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
        /// Fraction of the visible zoomed frame that acts as a "dead zone" around
        /// the current anchor. While the cursor stays inside this region the anchor
        /// (and therefore the camera) doesn't move. When the cursor crosses the
        /// edge, the anchor jumps to the cursor's current position and the EMA
        /// smoothly chases it. Higher = more cursor-stable camera; lower = camera
        /// follows the cursor more aggressively. 0.5 ≈ Screen Studio's "loose
        /// follow" feel — camera only moves when you really need it to.
        var panDeadZoneRatio: Double
        /// Time constant (seconds) for the low-pass filter that drives focus
        /// toward the anchor. Larger = heavier, smoother camera.
        var followTau: Double

        static let `default` = Options(
            preLead: 0.2,
            postHold: 2.0,
            easeIn: 0.6,
            easeOut: 0.6,
            dedupWindow: 1.5,
            dedupPixelRadius: 80,
            minBlockDuration: 0.5,
            defaultZoomLevel: 2.0,
            panDeadZoneRatio: 0.5,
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
                guard t >= 0, t <= durationSec else { return nil }
                return Click(time: t, x: x, y: y)
            }
            return nil
        }.sorted { $0.time < $1.time }
        let moves: [Move] = events.compactMap { event in
            if case .move(let x, let y, let t) = event {
                guard t >= 0, t <= durationSec else { return nil }
                return Move(time: t, x: x, y: y)
            }
            return nil
        }.sorted { $0.time < $1.time }
        guard !clicks.isEmpty else { return [] }

        var output: [ZoomBlock] = []

        func clampLastBlockEnd(to nextStart: Double) {
            guard !output.isEmpty else { return }
            var previous = output.removeLast()
            let previousEnd = CMTimeGetSeconds(previous.endTime)
            guard previousEnd > nextStart else {
                output.append(previous)
                return
            }

            let clampedEnd = CMTime(seconds: nextStart, preferredTimescale: timescale)
            previous.endTime = CMTimeMaximum(previous.startTime, clampedEnd)
            previous.focusKeyframes = previous.focusKeyframes.filter { $0.time <= previous.endTime }
            output.append(previous)
        }

        for click in clicks {
            let clickFocus = CGPoint(
                x: click.x / max(videoSize.width, 1),
                y: click.y / max(videoSize.height, 1)
            )
            let clickTime = CMTime(seconds: click.time, preferredTimescale: timescale)

            if let prev = output.last {
                let timeSincePrev = click.time - CMTimeGetSeconds(prev.endTime)
                let previousFocus = prev.focusKeyframes.last?.point ?? CGPoint(x: 0.5, y: 0.5)
                let pixelDist = hypot(
                    (clickFocus.x - previousFocus.x) * videoSize.width,
                    (clickFocus.y - previousFocus.y) * videoSize.height
                )
                if timeSincePrev < options.dedupWindow && pixelDist < options.dedupPixelRadius {
                    var extended = prev
                    let newEnd = min(click.time + options.postHold, durationSec)
                    extended.endTime = CMTime(seconds: newEnd, preferredTimescale: timescale)

                    // Dead-zone follow camera. The "anchor" is the camera's stable target
                    // — it only jumps when the cursor moves more than `panDeadZoneRatio` of
                    // the visible zoomed frame away from it. Inside that dead zone, the
                    // anchor doesn't move, the EMA converges to it, and the focus settles.
                    // This stops the per-cursor-sample drift that made the camera feel
                    // jittery during cursor pans.
                    if let lastKey = extended.focusKeyframes.last {
                        let lastKeyTime = CMTimeGetSeconds(lastKey.time)
                        let lastKeyPx = CGPoint(
                            x: lastKey.point.x * videoSize.width,
                            y: lastKey.point.y * videoSize.height
                        )

                        let z = max(extended.zoomLevel, 1.0)
                        let deadHalfW = (videoSize.width / z) * 0.5 * options.panDeadZoneRatio
                        let deadHalfH = (videoSize.height / z) * 0.5 * options.panDeadZoneRatio

                        var anchor = lastKeyPx
                        var smoothedFocus = lastKeyPx
                        var lastEmittedFocus = lastKeyPx
                        var lastSampleTime = lastKeyTime

                        var samples: [(t: Double, x: Double, y: Double)] = moves
                            .filter { $0.time > lastKeyTime && $0.time < click.time }
                            .map { ($0.time, $0.x, $0.y) }
                        samples.append((click.time, click.x, click.y))

                        var emittedHold = false
                        for sample in samples {
                            // Dead-zone gate: anchor only jumps when the cursor moves
                            // past the half-width/-height threshold from the current
                            // anchor. Inside the dead zone the anchor is frozen.
                            let dx = sample.x - anchor.x
                            let dy = sample.y - anchor.y
                            if abs(dx) > deadHalfW || abs(dy) > deadHalfH {
                                anchor = CGPoint(x: sample.x, y: sample.y)
                            }

                            // EMA: smoothedFocus eases toward the (possibly-just-jumped)
                            // anchor. When the anchor is stable and focus has caught up,
                            // this is a no-op so the camera stops moving cleanly.
                            let dt = max(sample.t - lastSampleTime, 0.0)
                            let alpha = 1.0 - exp(-dt / max(options.followTau, 0.001))
                            smoothedFocus.x += alpha * (anchor.x - smoothedFocus.x)
                            smoothedFocus.y += alpha * (anchor.y - smoothedFocus.y)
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
            clampLastBlockEnd(to: start)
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
            !block.focusKeyframes.isEmpty &&
            CMTimeGetSeconds(block.endTime) - CMTimeGetSeconds(block.startTime) >= options.minBlockDuration
        }
    }
}
