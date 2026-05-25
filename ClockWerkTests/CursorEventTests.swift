import XCTest
@testable import ClockWerk

final class CursorEventTests: XCTestCase {
    func test_moveEvent_roundTripsThroughJSONL() throws {
        let event = CursorEvent.move(x: 100.5, y: 200.25, t: 1.5)
        let line = try event.encodeAsJSONLine()
        XCTAssertTrue(line.hasSuffix("\n"))

        let decoded = try CursorEvent.decode(jsonLine: line)
        XCTAssertEqual(decoded, event)
    }

    func test_clickEvent_roundTripsThroughJSONL() throws {
        let event = CursorEvent.click(button: .left, x: 50, y: 60, t: 2.0, phase: .down)
        let line = try event.encodeAsJSONLine()
        let decoded = try CursorEvent.decode(jsonLine: line)
        XCTAssertEqual(decoded, event)
    }

    func test_jsonLineHasStableShape() throws {
        let event = CursorEvent.move(x: 1, y: 2, t: 3)
        let line = try event.encodeAsJSONLine()
        let json = String(line.dropLast())
        XCTAssertTrue(json.contains("\"kind\":\"move\""))
        XCTAssertTrue(json.contains("\"x\":1"))
        XCTAssertTrue(json.contains("\"y\":2"))
        XCTAssertTrue(json.contains("\"t\":3"))
    }

    func test_decodeMalformedLine_throws() {
        XCTAssertThrowsError(try CursorEvent.decode(jsonLine: "{not json"))
        XCTAssertThrowsError(try CursorEvent.decode(jsonLine: "\n"))
    }
}
