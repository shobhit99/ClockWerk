import XCTest
import CoreMedia
import CoreGraphics
@testable import ClockWerk

final class ZoomDetectorTests: XCTestCase {

    let videoSize = CGSize(width: 1920, height: 1080)
    let duration = CMTime(seconds: 30, preferredTimescale: 600)

    // MARK: - Block creation

    func test_noEvents_producesNoBlocks() {
        let blocks = ZoomDetector.detect(events: [], recordingDuration: duration, videoSize: videoSize)
        XCTAssertEqual(blocks.count, 0)
    }

    func test_singleClick_producesOneBlock_centeredOnClick() {
        let event = CursorEvent.click(button: .left, x: 960, y: 540, t: 2.0, phase: .down)
        let blocks = ZoomDetector.detect(events: [event], recordingDuration: duration, videoSize: videoSize)

        XCTAssertEqual(blocks.count, 1)
        let b = blocks[0]
        XCTAssertEqual(CMTimeGetSeconds(b.startTime), 1.8, accuracy: 0.01)
        XCTAssertEqual(CMTimeGetSeconds(b.endTime), 4.0, accuracy: 0.01)
        XCTAssertEqual(b.focusKeyframes.count, 1)
        XCTAssertEqual(b.focusKeyframes[0].point.x, 0.5, accuracy: 0.001)
        XCTAssertEqual(b.focusKeyframes[0].point.y, 0.5, accuracy: 0.001)
        XCTAssertEqual(b.source, .auto)
    }

    func test_twoClicks_farApartInTime_produceTwoBlocks() {
        let e1 = CursorEvent.click(button: .left, x: 960, y: 540, t: 2.0, phase: .down)
        let e2 = CursorEvent.click(button: .left, x: 960, y: 540, t: 10.0, phase: .down)
        let blocks = ZoomDetector.detect(events: [e1, e2], recordingDuration: duration, videoSize: videoSize)

        XCTAssertEqual(blocks.count, 2)
        XCTAssertEqual(blocks[0].focusKeyframes.count, 1)
        XCTAssertEqual(blocks[1].focusKeyframes.count, 1)
    }

    func test_clickNearEnd_blockClampedToRecordingDuration() {
        let event = CursorEvent.click(button: .left, x: 960, y: 540, t: 29.0, phase: .down)
        let blocks = ZoomDetector.detect(events: [event], recordingDuration: duration, videoSize: videoSize)

        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(CMTimeGetSeconds(blocks[0].endTime), 30.0, accuracy: 0.01)
    }

    func test_moveEventsAlone_produceNoBlocks() {
        let events: [CursorEvent] = [
            .move(x: 100, y: 100, t: 1.0),
            .move(x: 200, y: 200, t: 1.5),
        ]
        let blocks = ZoomDetector.detect(events: events, recordingDuration: duration, videoSize: videoSize)
        XCTAssertEqual(blocks.count, 0)
    }

    func test_mouseUpEvents_areIgnored() {
        let event = CursorEvent.click(button: .left, x: 100, y: 100, t: 2.0, phase: .up)
        let blocks = ZoomDetector.detect(events: [event], recordingDuration: duration, videoSize: videoSize)
        XCTAssertEqual(blocks.count, 0)
    }

    func test_allBlocksAreMarkedAuto() {
        let events: [CursorEvent] = [
            .click(button: .left, x: 100, y: 100, t: 2.0, phase: .down),
            .click(button: .left, x: 1800, y: 1000, t: 8.0, phase: .down),
        ]
        let blocks = ZoomDetector.detect(events: events, recordingDuration: duration, videoSize: videoSize)
        XCTAssertTrue(blocks.allSatisfy { $0.source == .auto })
    }

    // MARK: - Dead zone (cursor stays inside the anchor's 40% region)

    func test_twoClicks_closeInTimeAndSpace_stayInDeadZone() {
        let e1 = CursorEvent.click(button: .left, x: 960, y: 540, t: 2.0, phase: .down)
        let e2 = CursorEvent.click(button: .left, x: 970, y: 545, t: 3.0, phase: .down)
        let blocks = ZoomDetector.detect(events: [e1, e2], recordingDuration: duration, videoSize: videoSize)

        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(CMTimeGetSeconds(blocks[0].endTime), 5.0, accuracy: 0.01)
        XCTAssertEqual(blocks[0].focusKeyframes.count, 1)
    }

    func test_clusterOfClicksInSameArea_producesOneKeyframe() {
        let events: [CursorEvent] = [
            .click(button: .left, x: 960,  y: 540, t: 1.0, phase: .down),
            .click(button: .left, x: 980,  y: 530, t: 1.3, phase: .down),
            .click(button: .left, x: 950,  y: 550, t: 1.6, phase: .down),
            .click(button: .left, x: 1000, y: 560, t: 2.0, phase: .down),
        ]
        let blocks = ZoomDetector.detect(events: events, recordingDuration: duration, videoSize: videoSize)
        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(blocks[0].focusKeyframes.count, 1)
    }

    func test_movesWithinDeadZone_doNotProduceKeyframes() {
        let events: [CursorEvent] = [
            .click(button: .left, x: 960, y: 540, t: 1.0, phase: .down),
            .move(x: 970, y: 540, t: 1.1),
            .move(x: 1020, y: 545, t: 1.2),
            .move(x: 1140, y: 538, t: 1.4),
            .click(button: .left, x: 1100, y: 540, t: 1.5, phase: .down),
        ]
        let blocks = ZoomDetector.detect(events: events, recordingDuration: duration, videoSize: videoSize)
        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(blocks[0].focusKeyframes.count, 1)
    }

    // MARK: - Anchor commit (cursor crosses 40% boundary)

    func test_cursorOutsideDeadZone_anchorCommitsAndCameraFollows() {
        let events: [CursorEvent] = [
            .click(button: .left, x: 100, y: 540, t: 1.0, phase: .down),
            .move(x: 500, y: 540, t: 1.2),
            .move(x: 550, y: 540, t: 1.4),
            .move(x: 600, y: 540, t: 1.6),
            .move(x: 650, y: 540, t: 1.8),
            .click(button: .left, x: 700, y: 540, t: 2.0, phase: .down),
        ]
        let blocks = ZoomDetector.detect(events: events, recordingDuration: duration, videoSize: videoSize)
        XCTAssertEqual(blocks.count, 1)
        XCTAssertGreaterThan(blocks[0].focusKeyframes.count, 1)
        XCTAssertEqual(blocks[0].focusKeyframes[0].point.x, 100.0 / 1920.0, accuracy: 0.001)
        XCTAssertGreaterThan(blocks[0].focusKeyframes.last!.point.x, 100.0 / 1920.0)
    }
}
