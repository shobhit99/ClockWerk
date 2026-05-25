import Foundation
import CoreVideo

/// Drives time advancement for playback. Real impl uses `CVDisplayLink`; tests use `ManualPlaybackClock`.
protocol PlaybackClock: AnyObject, Sendable {
    /// Starts ticking. `tick(deltaSeconds:)` callback fires on the main thread.
    func start(_ tick: @escaping @MainActor (Double) -> Void)
    func stop()
}

/// Real impl backed by CVDisplayLink.
final class RealPlaybackClock: PlaybackClock, @unchecked Sendable {
    private var displayLink: CVDisplayLink?
    private var callback: (@MainActor (Double) -> Void)?
    private var lastTimestamp: Double = 0
    private let lock = NSLock()

    func start(_ tick: @escaping @MainActor (Double) -> Void) {
        lock.lock()
        callback = tick
        lastTimestamp = 0
        lock.unlock()

        var link: CVDisplayLink?
        CVDisplayLinkCreateWithActiveCGDisplays(&link)
        guard let link else { return }

        CVDisplayLinkSetOutputHandler(link) { [weak self] _, inNow, _, _, _ in
            guard let self else { return kCVReturnSuccess }
            let nowSeconds = Double(inNow.pointee.videoTime) / Double(inNow.pointee.videoTimeScale)
            let delta: Double
            self.lock.lock()
            let last = self.lastTimestamp
            if last == 0 {
                delta = 1.0 / 60.0
            } else {
                delta = nowSeconds - last
            }
            self.lastTimestamp = nowSeconds
            let cb = self.callback
            self.lock.unlock()
            if let cb {
                Task { @MainActor in cb(delta) }
            }
            return kCVReturnSuccess
        }

        CVDisplayLinkStart(link)
        lock.lock()
        displayLink = link
        lock.unlock()
    }

    func stop() {
        lock.lock()
        let link = displayLink
        displayLink = nil
        callback = nil
        lock.unlock()
        if let link {
            CVDisplayLinkStop(link)
        }
    }
}
