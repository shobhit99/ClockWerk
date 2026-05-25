import XCTest
import CoreMedia
@testable import ClockWerk

final class RecordingSessionTests: XCTestCase {
    func test_initialState_isIdle() async {
        let session = RecordingSession()
        let state = await session.state
        if case .idle = state {} else { XCTFail("expected idle") }
    }

    func test_prepareCallsAllSources() async throws {
        let screen = MockCaptureSource()
        let mic = MockCaptureSource()
        let cursor = MockCaptureSource()
        let session = RecordingSession()

        try await session.prepare(screen: screen, mic: mic, cursor: cursor)

        let screenEvents = await screen.events
        let micEvents = await mic.events
        let cursorEvents = await cursor.events
        XCTAssertEqual(screenEvents, [.prepared])
        XCTAssertEqual(micEvents, [.prepared])
        XCTAssertEqual(cursorEvents, [.prepared])

        let state = await session.state
        if case .ready = state {} else { XCTFail("expected ready, got \(state)") }
    }

    func test_prepareThrowsIfAnySourceThrows() async {
        let screen = MockCaptureSource()
        let mic = MockCaptureSource()
        await mic.setPrepareError(CaptureError.noAudioDevice)
        let cursor = MockCaptureSource()
        let session = RecordingSession()

        do {
            try await session.prepare(screen: screen, mic: mic, cursor: cursor)
            XCTFail("expected throw")
        } catch let e as CaptureError {
            XCTAssertEqual(e, .noAudioDevice)
        } catch {
            XCTFail("wrong error type: \(error)")
        }
    }

    func test_startCallsAllSourcesWithSameAnchor() async throws {
        let screen = MockCaptureSource()
        let mic = MockCaptureSource()
        let cursor = MockCaptureSource()
        let anchor = CMTime(value: 5_000, timescale: 1_000)
        let session = RecordingSession(clock: Clock { anchor })

        try await session.prepare(screen: screen, mic: mic, cursor: cursor)
        try await session.start()

        let screenEvents = await screen.events
        let micEvents = await mic.events
        let cursorEvents = await cursor.events
        XCTAssertEqual(screenEvents, [.prepared, .started(anchor)])
        XCTAssertEqual(micEvents, [.prepared, .started(anchor)])
        XCTAssertEqual(cursorEvents, [.prepared, .started(anchor)])
    }

    func test_stopCallsAllSources() async throws {
        let screen = MockCaptureSource()
        let mic = MockCaptureSource()
        let cursor = MockCaptureSource()
        let session = RecordingSession()
        try await session.prepare(screen: screen, mic: mic, cursor: cursor)
        try await session.start()

        await session.stop()

        let screenEvents = await screen.events
        let micEvents = await mic.events
        let cursorEvents = await cursor.events
        XCTAssertTrue(screenEvents.contains(.stopped))
        XCTAssertTrue(micEvents.contains(.stopped))
        XCTAssertTrue(cursorEvents.contains(.stopped))

        let state = await session.state
        if case .idle = state {} else { XCTFail("expected idle, got \(state)") }
    }

    func test_startWhenNotReady_throwsBusy() async {
        let session = RecordingSession()
        do {
            try await session.start()
            XCTFail("expected throw")
        } catch let e as CaptureError {
            XCTAssertEqual(e, .busy)
        } catch {
            XCTFail("wrong error type: \(error)")
        }
    }
}

extension RecordingSessionTests {
    func test_cursorSource_emitsEventsFromTap() async throws {
        let tap = FakeMouseEventTap()
        let source = CursorCaptureSource(tap: tap, clock: Clock { .zero })

        // Skip prepare() here: FakeMouseEventTap has no permissions to verify,
        // and calling prepare() calls tap.start()+tap.stop() which permanently
        // finishes the fake's AsyncStream. We test prepare() permission-check
        // behavior separately. Here we only test event-flow through start/emit/stop.
        try await source.start(at: .zero)

        // Collect events in a Task that returns the results to avoid Swift 6 data-race
        // warnings from mutating a shared local var across task boundaries.
        let collectTask = Task<[CursorEvent], Never> {
            var buf: [CursorEvent] = []
            for await ev in await source.events {
                buf.append(ev)
                if buf.count >= 2 { break }
            }
            return buf
        }

        // Emit after the consumer task is running to avoid race between emit and loop start
        try await Task.sleep(nanoseconds: 10_000_000)
        await tap.emit(.moved(x: 100, y: 200, hostNanos: 1_000_000_000))
        await tap.emit(.mouseDown(button: .left, x: 100, y: 200, hostNanos: 1_100_000_000))

        // Give the event loop a moment to process
        try await Task.sleep(nanoseconds: 100_000_000)
        await source.stop()
        let received = await collectTask.value

        XCTAssertEqual(received.count, 2)
        if case .move(let x, _, _) = received[0] { XCTAssertEqual(x, 100) }
        else { XCTFail("expected move") }
        if case .click(_, _, _, _, let phase) = received[1] { XCTAssertEqual(phase, .down) }
        else { XCTFail("expected click") }
    }
}
