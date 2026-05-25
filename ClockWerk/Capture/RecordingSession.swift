import Foundation
import CoreMedia
import os

actor RecordingSession {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "session")

    enum State: Equatable, Sendable {
        case idle
        case ready
        case recording(startedAt: CMTime)
        case finalizing
        case error(String)
    }

    private(set) var state: State = .idle
    private let clock: Clock

    private var screen: (any CaptureSource)?
    private var mic: (any CaptureSource)?
    private var cursor: (any CaptureSource)?

    private let stateContinuation: AsyncStream<State>.Continuation
    let stateStream: AsyncStream<State>

    init(clock: Clock = .hostTime) {
        self.clock = clock
        var cont: AsyncStream<State>.Continuation!
        self.stateStream = AsyncStream { cont = $0 }
        self.stateContinuation = cont
        self.stateContinuation.yield(.idle)
    }

    func prepare(
        screen: any CaptureSource,
        mic: any CaptureSource,
        cursor: any CaptureSource
    ) async throws {
        guard case .idle = state else { throw CaptureError.busy }
        self.screen = screen
        self.mic = mic
        self.cursor = cursor

        let s = screen, m = mic, c = cursor
        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask { try await s.prepare() }
                group.addTask { try await m.prepare() }
                group.addTask { try await c.prepare() }
                try await group.waitForAll()
            }
        } catch {
            // Reset to .idle so the user can retry. Drop source references —
            // partial setups can be reconstructed cleanly on the next attempt.
            self.screen = nil; self.mic = nil; self.cursor = nil
            transition(.idle)
            throw error
        }
        transition(.ready)
    }

    func start() async throws {
        guard case .ready = state else { throw CaptureError.busy }
        guard let screen, let mic, let cursor else { throw CaptureError.busy }

        let anchor = clock.now()
        let s = screen, m = mic, c = cursor
        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask { try await s.start(at: anchor) }
                group.addTask { try await m.start(at: anchor) }
                group.addTask { try await c.start(at: anchor) }
                try await group.waitForAll()
            }
        } catch {
            // Try to clean up any sources that did start, then reset to .idle for retry.
            async let _: Void = s.stop()
            async let _: Void = m.stop()
            async let _: Void = c.stop()
            self.screen = nil; self.mic = nil; self.cursor = nil
            transition(.idle)
            throw error
        }
        transition(.recording(startedAt: anchor))
    }

    func stop() async {
        guard case .recording = state else { return }
        transition(.finalizing)

        await withTaskGroup(of: Void.self) { group in
            if let s = screen { group.addTask { await s.stop() } }
            if let m = mic    { group.addTask { await m.stop() } }
            if let c = cursor { group.addTask { await c.stop() } }
        }

        screen = nil; mic = nil; cursor = nil
        transition(.idle)
    }

    private func transition(_ next: State) {
        Self.logger.info("state: \(String(describing: self.state), privacy: .public) → \(String(describing: next), privacy: .public)")
        state = next
        stateContinuation.yield(next)
    }
}
