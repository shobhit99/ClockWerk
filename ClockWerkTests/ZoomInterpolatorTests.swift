import XCTest
import CoreMedia
import CoreGraphics
@testable import ClockWerk

final class ZoomInterpolatorTests: XCTestCase {

    private func block(
        start: Double, end: Double,
        easeIn: Double = 0.4, easeOut: Double = 0.6,
        zoomLevel: Double = 2.0,
        focus: CGPoint = CGPoint(x: 0.3, y: 0.7)
    ) -> ZoomBlock {
        ZoomBlock(
            id: UUID(),
            startTime: CMTime(seconds: start, preferredTimescale: 600),
            endTime: CMTime(seconds: end, preferredTimescale: 600),
            easeInDuration: CMTime(seconds: easeIn, preferredTimescale: 600),
            easeOutDuration: CMTime(seconds: easeOut, preferredTimescale: 600),
            zoomLevel: zoomLevel,
            focusPoint: focus,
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
}
