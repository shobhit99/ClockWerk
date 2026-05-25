import Foundation
@testable import ClockWerk

actor FakeMouseEventTap: MouseEventTap {
    private let cont: AsyncStream<MouseTapEvent>.Continuation
    let events: AsyncStream<MouseTapEvent>
    private(set) var started = false
    private(set) var stopped = false

    init() {
        var c: AsyncStream<MouseTapEvent>.Continuation!
        self.events = AsyncStream(bufferingPolicy: .unbounded) { c = $0 }
        self.cont = c
    }

    func start() async throws { started = true }

    func stop() async {
        stopped = true
        cont.finish()
    }

    func emit(_ event: MouseTapEvent) {
        cont.yield(event)
    }
}
