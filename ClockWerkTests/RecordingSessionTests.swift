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
