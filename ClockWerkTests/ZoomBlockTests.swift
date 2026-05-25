import XCTest
import CoreMedia
@testable import ClockWerk

final class ZoomBlockTests: XCTestCase {

    func test_init_clampszoomLevelToOneToEightRange() {
        let low = ZoomBlock.make(zoomLevel: 0.5)
        XCTAssertEqual(low.zoomLevel, 1.0, accuracy: 0.0001)

        let high = ZoomBlock.make(zoomLevel: 99.0)
        XCTAssertEqual(high.zoomLevel, 8.0, accuracy: 0.0001)

        let valid = ZoomBlock.make(zoomLevel: 2.5)
        XCTAssertEqual(valid.zoomLevel, 2.5, accuracy: 0.0001)
    }

    func test_init_clampsKeyframesToUnitSquare() {
        let kf = FocusKeyframe(
            time: CMTime(seconds: 0.5, preferredTimescale: 600),
            point: CGPoint(x: -0.5, y: 1.5)
        )
        let block = ZoomBlock.make(focusKeyframes: [kf])
        XCTAssertEqual(block.focusKeyframes[0].point.x, 0.0, accuracy: 0.0001)
        XCTAssertEqual(block.focusKeyframes[0].point.y, 1.0, accuracy: 0.0001)
    }

    func test_init_clampsDurationsToNonNegative() {
        let b = ZoomBlock.make(easeInDuration: -1.0, easeOutDuration: -0.5)
        XCTAssertEqual(CMTimeGetSeconds(b.easeInDuration), 0, accuracy: 0.0001)
        XCTAssertEqual(CMTimeGetSeconds(b.easeOutDuration), 0, accuracy: 0.0001)
    }

    func test_jsonRoundTrips() throws {
        let kf = FocusKeyframe(
            time: CMTime(seconds: 1.5, preferredTimescale: 600),
            point: CGPoint(x: 0.25, y: 0.75)
        )
        let original = ZoomBlock.make(
            startSeconds: 1.5, endSeconds: 4.0,
            easeInDuration: 0.4, easeOutDuration: 0.6,
            zoomLevel: 2.5,
            focusKeyframes: [kf],
            source: .manual
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(ZoomBlock.self, from: data)

        XCTAssertEqual(decoded.id, original.id)
        XCTAssertEqual(CMTimeGetSeconds(decoded.startTime), 1.5, accuracy: 0.001)
        XCTAssertEqual(CMTimeGetSeconds(decoded.endTime), 4.0, accuracy: 0.001)
        XCTAssertEqual(decoded.zoomLevel, 2.5, accuracy: 0.0001)
        XCTAssertEqual(decoded.focusKeyframes.count, 1)
        XCTAssertEqual(decoded.focusKeyframes[0].point.x, 0.25, accuracy: 0.0001)
        XCTAssertEqual(decoded.focusKeyframes[0].point.y, 0.75, accuracy: 0.0001)
        XCTAssertEqual(CMTimeGetSeconds(decoded.focusKeyframes[0].time), 1.5, accuracy: 0.001)
        XCTAssertEqual(decoded.source, .manual)
    }

    func test_decodingWithoutSourceField_defaultsToAuto() throws {
        let json = """
        {
          "id": "BEEFBEEF-BEEF-BEEF-BEEF-BEEFBEEFBEEF",
          "start_seconds": 1.0,
          "end_seconds": 3.0,
          "ease_in_seconds": 0.4,
          "ease_out_seconds": 0.6,
          "zoom_level": 2.0,
          "focus_keyframes": [{"time_seconds": 1.0, "x": 0.5, "y": 0.5}]
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(ZoomBlock.self, from: json)
        XCTAssertEqual(decoded.source, .auto)
    }

    func test_decodingOldJSONWithFocusXY_synthesizesKeyframe() throws {
        let json = """
        {
          "id": "BEEFBEEF-BEEF-BEEF-BEEF-BEEFBEEFBEEF",
          "start_seconds": 1.0,
          "end_seconds": 3.0,
          "ease_in_seconds": 0.4,
          "ease_out_seconds": 0.6,
          "zoom_level": 2.0,
          "focus_x": 0.3,
          "focus_y": 0.7
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(ZoomBlock.self, from: json)
        XCTAssertEqual(decoded.focusKeyframes.count, 1)
        XCTAssertEqual(decoded.focusKeyframes[0].point.x, 0.3, accuracy: 0.0001)
        XCTAssertEqual(decoded.focusKeyframes[0].point.y, 0.7, accuracy: 0.0001)
        // Keyframe should be synthesized at startTime
        XCTAssertEqual(CMTimeGetSeconds(decoded.focusKeyframes[0].time), 1.0, accuracy: 0.001)
    }
}

private extension ZoomBlock {
    static func make(
        id: UUID = UUID(),
        startSeconds: Double = 0,
        endSeconds: Double = 1,
        easeInDuration: Double = 0.4,
        easeOutDuration: Double = 0.6,
        zoomLevel: Double = 2.0,
        focusKeyframes: [FocusKeyframe] = [
            FocusKeyframe(
                time: CMTime(seconds: 0.5, preferredTimescale: 600),
                point: CGPoint(x: 0.5, y: 0.5)
            )
        ],
        source: ZoomBlock.Source = .auto
    ) -> ZoomBlock {
        ZoomBlock(
            id: id,
            startTime: CMTime(seconds: startSeconds, preferredTimescale: 600),
            endTime: CMTime(seconds: endSeconds, preferredTimescale: 600),
            easeInDuration: CMTime(seconds: easeInDuration, preferredTimescale: 600),
            easeOutDuration: CMTime(seconds: easeOutDuration, preferredTimescale: 600),
            zoomLevel: zoomLevel,
            focusKeyframes: focusKeyframes,
            source: source
        )
    }
}
