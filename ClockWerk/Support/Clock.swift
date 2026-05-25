import Foundation
import CoreMedia

/// Test seam over the host clock. In production this just forwards to CMClockGetHostTimeClock.
struct Clock: Sendable {
    private let _now: @Sendable () -> CMTime

    init(_ now: @escaping @Sendable () -> CMTime) { self._now = now }

    func now() -> CMTime { _now() }

    static let hostTime: Clock = .init {
        CMClockGetTime(CMClockGetHostTimeClock())
    }
}
