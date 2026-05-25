import Foundation
@testable import ClockWerk

/// Test clock — does not auto-tick. Call `advance(by:)` from the test to simulate frames.
@MainActor
final class ManualPlaybackClock: PlaybackClock, @unchecked Sendable {
    private var callback: (@MainActor (Double) -> Void)?
    private(set) var isRunning = false

    nonisolated func start(_ tick: @escaping @MainActor (Double) -> Void) {
        MainActor.assumeIsolated {
            self.callback = tick
            self.isRunning = true
        }
    }

    nonisolated func stop() {
        MainActor.assumeIsolated {
            self.isRunning = false
            self.callback = nil
        }
    }

    /// Synchronously fire a tick with the given delta. Test-only.
    func advance(by deltaSeconds: Double) {
        guard isRunning, let cb = callback else { return }
        cb(deltaSeconds)
    }
}
