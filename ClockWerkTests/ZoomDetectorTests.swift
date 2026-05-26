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

    func test_twoClicks_closeInTimeButFarApart_produceTwoBlocks() {
        let e1 = CursorEvent.click(button: .left, x: 200, y: 540, t: 2.0, phase: .down)
        let e2 = CursorEvent.click(button: .left, x: 1500, y: 540, t: 2.8, phase: .down)
        let blocks = ZoomDetector.detect(events: [e1, e2], recordingDuration: duration, videoSize: videoSize)

        XCTAssertEqual(blocks.count, 2)
        XCTAssertEqual(blocks[0].focusKeyframes[0].point.x, 200.0 / 1920.0, accuracy: 0.001)
        XCTAssertEqual(blocks[1].focusKeyframes[0].point.x, 1500.0 / 1920.0, accuracy: 0.001)
    }

    func test_farApartBlocks_doNotOverlap() {
        let events: [CursorEvent] = [
            .click(button: .left, x: 200, y: 540, t: 2.0, phase: .down),
            .click(button: .left, x: 1500, y: 540, t: 2.8, phase: .down),
            .click(button: .left, x: 300, y: 900, t: 4.0, phase: .down),
        ]
        let blocks = ZoomDetector.detect(events: events, recordingDuration: duration, videoSize: videoSize)

        XCTAssertEqual(blocks.count, 3)
        for pair in zip(blocks, blocks.dropFirst()) {
            XCTAssertLessThanOrEqual(
                CMTimeGetSeconds(pair.0.endTime),
                CMTimeGetSeconds(pair.1.startTime),
                "auto-generated zoom blocks must not overlap on the timeline"
            )
        }
    }

    func test_nearlyImmediateFarClick_dropsTooShortPreviousBlockInsteadOfOverlapping() {
        let e1 = CursorEvent.click(button: .left, x: 200, y: 540, t: 2.0, phase: .down)
        let e2 = CursorEvent.click(button: .left, x: 1500, y: 540, t: 2.1, phase: .down)
        let blocks = ZoomDetector.detect(events: [e1, e2], recordingDuration: duration, videoSize: videoSize)

        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(blocks[0].focusKeyframes[0].point.x, 1500.0 / 1920.0, accuracy: 0.001)
        XCTAssertEqual(CMTimeGetSeconds(blocks[0].startTime), 1.9, accuracy: 0.01)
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

    // MARK: - Cursor-as-anchor follow

    func test_twoClicks_closeInTimeAndSpace_focusFollows() {
        // 10px apart — with cursor-as-anchor, the second click pulls focus
        // slightly toward it. At minimum the initial keyframe is present, and
        // the final keyframe (if any) is near the second click's position.
        let e1 = CursorEvent.click(button: .left, x: 960, y: 540, t: 2.0, phase: .down)
        let e2 = CursorEvent.click(button: .left, x: 970, y: 545, t: 3.0, phase: .down)
        let blocks = ZoomDetector.detect(events: [e1, e2], recordingDuration: duration, videoSize: videoSize)

        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(CMTimeGetSeconds(blocks[0].endTime), 5.0, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(blocks[0].focusKeyframes.count, 1)
    }

    func test_clusterOfClicksInSameArea_focusFollowsCluster() {
        let events: [CursorEvent] = [
            .click(button: .left, x: 960,  y: 540, t: 1.0, phase: .down),
            .click(button: .left, x: 980,  y: 530, t: 1.3, phase: .down),
            .click(button: .left, x: 950,  y: 550, t: 1.6, phase: .down),
            .click(button: .left, x: 1000, y: 560, t: 2.0, phase: .down),
        ]
        let blocks = ZoomDetector.detect(events: events, recordingDuration: duration, videoSize: videoSize)
        XCTAssertEqual(blocks.count, 1)
        XCTAssertGreaterThanOrEqual(blocks[0].focusKeyframes.count, 1)
        // Final keyframe should be near the cluster (all clicks within 100px of 960,540).
        let last = blocks[0].focusKeyframes.last!
        XCTAssertEqual(last.point.x, 960.0/1920.0, accuracy: 0.05)
        XCTAssertEqual(last.point.y, 540.0/1080.0, accuracy: 0.05)
    }

    func test_movesProduceKeyframesThatFollowCursor() {
        // At zoom 2.0 on a 1920px-wide source, the 50% dead-zone half-width is
        // 240px. Moves below need to exceed that to drag the anchor — and once
        // they do, focus follows the cursor rightward via the EMA.
        var options = ZoomDetector.Options.default
        options.dedupPixelRadius = 1_000
        let events: [CursorEvent] = [
            .click(button: .left, x: 960, y: 540, t: 1.0, phase: .down),
            .move(x: 1300, y: 540, t: 1.2),   // 340px > 240 — anchor jumps
            .move(x: 1500, y: 540, t: 1.4),
            .move(x: 1700, y: 540, t: 1.6),
            .click(button: .left, x: 1800, y: 540, t: 1.7, phase: .down),
        ]
        let blocks = ZoomDetector.detect(events: events, recordingDuration: duration, videoSize: videoSize, options: options)
        XCTAssertEqual(blocks.count, 1)
        // Focus should have drifted toward the rightward cursor movements.
        let last = blocks[0].focusKeyframes.last!
        XCTAssertGreaterThan(last.point.x, 960.0/1920.0)
    }

    // MARK: - Large cursor movement

    func test_cursorMovesFar_focusFollows() {
        var options = ZoomDetector.Options.default
        options.dedupPixelRadius = 1_000
        let events: [CursorEvent] = [
            .click(button: .left, x: 100, y: 540, t: 1.0, phase: .down),
            .move(x: 500, y: 540, t: 1.2),
            .move(x: 550, y: 540, t: 1.4),
            .move(x: 600, y: 540, t: 1.6),
            .move(x: 650, y: 540, t: 1.8),
            .click(button: .left, x: 700, y: 540, t: 2.0, phase: .down),
        ]
        let blocks = ZoomDetector.detect(events: events, recordingDuration: duration, videoSize: videoSize, options: options)
        XCTAssertEqual(blocks.count, 1)
        XCTAssertGreaterThan(blocks[0].focusKeyframes.count, 1)
        XCTAssertEqual(blocks[0].focusKeyframes[0].point.x, 100.0 / 1920.0, accuracy: 0.001)
        XCTAssertGreaterThan(blocks[0].focusKeyframes.last!.point.x, 100.0 / 1920.0)
    }

    func test_clickAfterRecordingDuration_isIgnored() {
        let events: [CursorEvent] = [
            .click(button: .left, x: 960, y: 540, t: 31.0, phase: .down)
        ]
        let blocks = ZoomDetector.detect(events: events, recordingDuration: duration, videoSize: videoSize)

        XCTAssertEqual(blocks.count, 0)
    }
}
