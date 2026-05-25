import Foundation
import CoreMedia
import os
import ApplicationServices

actor CursorCaptureSource: CaptureSource {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "cursor")

    private let tap: any MouseEventTap
    private let clock: Clock
    nonisolated private let cont: AsyncStream<CursorEvent>.Continuation
    nonisolated let events: AsyncStream<CursorEvent>

    private var consumeTask: Task<Void, Never>?
    private var anchorHostTime: CMTime?
    private var lastMoveEmittedNanos: UInt64 = 0
    private let minMoveIntervalNanos: UInt64 = 8_300_000 // ~120 Hz

    /// Set in prepare() based on Accessibility permission. If false, start()/stop() are no-ops
    /// and the cursor stream stays empty. Recording proceeds without cursor metadata —
    /// cursor.jsonl is just empty.
    ///
    /// Defaults to true so tests that inject a `FakeMouseEventTap` and skip prepare() still
    /// receive events. Production callers always go through prepare() first, which sets it
    /// based on the actual AX check.
    private var hasAccessibilityPermission: Bool = true

    init(tap: any MouseEventTap, clock: Clock = .hostTime) {
        self.tap = tap
        self.clock = clock
        var c: AsyncStream<CursorEvent>.Continuation!
        self.events = AsyncStream(bufferingPolicy: .bufferingNewest(4096)) { c = $0 }
        self.cont = c
    }

    func prepare() async throws {
        // Cursor capture is optional. If Accessibility isn't granted, log it and let the
        // recording proceed with no cursor track. Don't throw — the alternative is the
        // entire recording failing for an optional feature.
        hasAccessibilityPermission = AXIsProcessTrusted()
        if !hasAccessibilityPermission {
            Self.logger.warning("Accessibility permission not granted; cursor capture disabled for this session. cursor.jsonl will be empty.")
        }
    }

    func start(at hostTime: CMTime) async throws {
        anchorHostTime = hostTime
        guard hasAccessibilityPermission else {
            // No tap installed; the events AsyncStream simply never emits.
            return
        }
        try await tap.start()

        let localTap = tap
        consumeTask = Task { [weak self] in
            for await event in await localTap.events {
                guard let self else { break }
                await self.handle(event)
            }
        }
    }

    func stop() async {
        consumeTask?.cancel()
        consumeTask = nil
        if hasAccessibilityPermission {
            await tap.stop()
        }
        cont.finish()
    }

    private func handle(_ event: MouseTapEvent) {
        switch event {
        case .moved(let x, let y, let nanos):
            if nanos &- lastMoveEmittedNanos < minMoveIntervalNanos { return }
            lastMoveEmittedNanos = nanos
            cont.yield(.move(x: x, y: y, t: secondsSinceAnchor(nanos)))
        case .mouseDown(let button, let x, let y, let nanos):
            cont.yield(.click(button: btn(button), x: x, y: y, t: secondsSinceAnchor(nanos), phase: .down))
        case .mouseUp(let button, let x, let y, let nanos):
            cont.yield(.click(button: btn(button), x: x, y: y, t: secondsSinceAnchor(nanos), phase: .up))
        case .tapDisabled:
            Self.logger.warning("cursor event tap disabled; closing stream")
            cont.finish()
        }
    }

    private func secondsSinceAnchor(_ nanos: UInt64) -> Double {
        let eventTime = CMTime(value: CMTimeValue(nanos), timescale: 1_000_000_000)
        let anchor = anchorHostTime ?? .zero
        return CMTimeGetSeconds(CMTimeSubtract(eventTime, anchor))
    }

    private func btn(_ id: MouseTapEvent.ButtonId) -> CursorEvent.Button {
        switch id {
        case .left: return .left
        case .right: return .right
        case .other: return .other
        }
    }
}
