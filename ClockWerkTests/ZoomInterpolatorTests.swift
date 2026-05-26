import XCTest
import CoreMedia
import CoreGraphics
@testable import ClockWerk

final class ZoomInterpolatorTests: XCTestCase {

    /// Convenience helper: build a ZoomBlock with a single focus keyframe.
    /// Keyframe time is placed at startTime + easeIn so it falls in the hold phase,
    /// preserving the same test semantics as before the multi-keyframe refactor.
    private func block(
        start: Double, end: Double,
        easeIn: Double = 0.4, easeOut: Double = 0.6,
        zoomLevel: Double = 2.0,
        focus: CGPoint = CGPoint(x: 0.3, y: 0.7)
    ) -> ZoomBlock {
        let startTime = CMTime(seconds: start, preferredTimescale: 600)
        let kfTime = CMTime(seconds: start + easeIn, preferredTimescale: 600)
        return ZoomBlock(
            id: UUID(),
            startTime: startTime,
            endTime: CMTime(seconds: end, preferredTimescale: 600),
            easeInDuration: CMTime(seconds: easeIn, preferredTimescale: 600),
            easeOutDuration: CMTime(seconds: easeOut, preferredTimescale: 600),
            zoomLevel: zoomLevel,
            focusKeyframes: [FocusKeyframe(time: kfTime, point: focus)],
            source: .auto
        )
    }

    private func time(_ s: Double) -> CMTime {
        CMTime(seconds: s, preferredTimescale: 600)
    }

    func test_noBlocks_returnsIdentityState() {
        let state = ZoomInterpolator.state(at: time(1.0), blocks: [])
        XCTAssertEqual(state.zoom, 1.0, accuracy: 0.0001)
        XCTAssertEqual(state.focusPoint.x, 0.5, accuracy: 0.0001)
        XCTAssertEqual(state.focusPoint.y, 0.5, accuracy: 0.0001)
    }

    func test_timeBeforeAllBlocks_returnsIdentityState() {
        let b = block(start: 5.0, end: 10.0)
        let state = ZoomInterpolator.state(at: time(2.0), blocks: [b])
        XCTAssertEqual(state.zoom, 1.0, accuracy: 0.0001)
    }

    func test_timeAfterAllBlocks_returnsIdentityState() {
        let b = block(start: 5.0, end: 10.0)
        let state = ZoomInterpolator.state(at: time(15.0), blocks: [b])
        XCTAssertEqual(state.zoom, 1.0, accuracy: 0.0001)
    }

    func test_timeInHoldPhase_returnsFullBlockState() {
        let b = block(start: 5.0, end: 10.0, easeIn: 0.4, easeOut: 0.6, zoomLevel: 2.5,
                      focus: CGPoint(x: 0.25, y: 0.75))
        let state = ZoomInterpolator.state(at: time(7.0), blocks: [b])
        XCTAssertEqual(state.zoom, 2.5, accuracy: 0.0001)
        XCTAssertEqual(state.focusPoint.x, 0.25, accuracy: 0.0001)
        XCTAssertEqual(state.focusPoint.y, 0.75, accuracy: 0.0001)
    }

    func test_easeInProgresses_zoomIncreasesMonotonically() {
        let b = block(start: 5.0, end: 10.0, easeIn: 1.0, easeOut: 1.0, zoomLevel: 3.0)
        let z1 = ZoomInterpolator.state(at: time(5.1), blocks: [b]).zoom
        let z2 = ZoomInterpolator.state(at: time(5.5), blocks: [b]).zoom
        let z3 = ZoomInterpolator.state(at: time(5.9), blocks: [b]).zoom
        XCTAssertLessThan(z1, z2)
        XCTAssertLessThan(z2, z3)
        XCTAssertGreaterThan(z1, 1.0)
        XCTAssertLessThan(z3, 3.0)
    }

    func test_easeOutProgresses_zoomDecreasesMonotonically() {
        let b = block(start: 5.0, end: 10.0, easeIn: 1.0, easeOut: 1.0, zoomLevel: 3.0)
        let z1 = ZoomInterpolator.state(at: time(9.1), blocks: [b]).zoom
        let z2 = ZoomInterpolator.state(at: time(9.5), blocks: [b]).zoom
        let z3 = ZoomInterpolator.state(at: time(9.9), blocks: [b]).zoom
        XCTAssertGreaterThan(z1, z2)
        XCTAssertGreaterThan(z2, z3)
        XCTAssertLessThan(z1, 3.0)
        XCTAssertGreaterThan(z3, 1.0)
    }

    func test_overlappingBlocks_laterStartTimeWins() {
        let earlier = block(start: 5.0, end: 10.0, zoomLevel: 2.0, focus: CGPoint(x: 0.1, y: 0.1))
        let later = block(start: 7.0, end: 12.0, zoomLevel: 3.0, focus: CGPoint(x: 0.9, y: 0.9))
        let state = ZoomInterpolator.state(at: time(8.0), blocks: [earlier, later])
        XCTAssertEqual(state.zoom, 3.0, accuracy: 0.0001)
        XCTAssertEqual(state.focusPoint.x, 0.9, accuracy: 0.0001)
    }

    func test_multiKeyframeBlock_focusPansBetweenKeyframes() {
        let kf1 = FocusKeyframe(time: CMTime(seconds: 1.0, preferredTimescale: 600), point: CGPoint(x: 0.1, y: 0.1))
        let kf2 = FocusKeyframe(time: CMTime(seconds: 2.0, preferredTimescale: 600), point: CGPoint(x: 0.9, y: 0.9))
        let block = ZoomBlock(
            id: UUID(),
            startTime: CMTime(seconds: 0.5, preferredTimescale: 600),
            endTime: CMTime(seconds: 2.5, preferredTimescale: 600),
            easeInDuration: CMTime(seconds: 0.4, preferredTimescale: 600),
            easeOutDuration: CMTime(seconds: 0.4, preferredTimescale: 600),
            zoomLevel: 2.0,
            focusKeyframes: [kf1, kf2],
            source: .auto
        )
        // At kf1 time, focus should be at kf1.point (hold phase, panFocus returns first keyframe)
        let s1 = ZoomInterpolator.state(at: kf1.time, blocks: [block])
        XCTAssertEqual(s1.focusPoint.x, 0.1, accuracy: 0.05)
        // At kf2 time, focus should be at kf2.point (hold phase, panFocus returns last keyframe)
        let s2 = ZoomInterpolator.state(at: kf2.time, blocks: [block])
        XCTAssertEqual(s2.focusPoint.x, 0.9, accuracy: 0.05)
        // Halfway between kf1 and kf2 in *time*, focus has already moved most of the
        // way due to ease-out cubic (fast at start, slow at end). easeOut(0.5) = 0.875,
        // so x ≈ 0.1 + 0.875 * (0.9 - 0.1) = 0.8.
        let sMid = ZoomInterpolator.state(at: CMTime(seconds: 1.5, preferredTimescale: 600), blocks: [block])
        XCTAssertGreaterThan(sMid.focusPoint.x, 0.7)
        XCTAssertLessThan(sMid.focusPoint.x, 0.85)
    }
}
