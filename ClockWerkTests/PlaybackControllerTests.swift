import XCTest
import CoreMedia
@testable import ClockWerk

@MainActor
final class PlaybackControllerTests: XCTestCase {

    func test_initialState_isPaused_atTrimIn() {
        let clock = ManualPlaybackClock()
        let trim = TrimRange(
            inTime: CMTime(seconds: 2, preferredTimescale: 600),
            outTime: CMTime(seconds: 8, preferredTimescale: 600)
        )
        let controller = PlaybackController(clock: clock, trim: trim, duration: CMTime(seconds: 10, preferredTimescale: 600))

        XCTAssertFalse(controller.isPlaying)
        XCTAssertEqual(CMTimeGetSeconds(controller.currentTime), 2.0, accuracy: 0.001)
    }

    func test_play_advancesTimeOnTick() {
        let clock = ManualPlaybackClock()
        let trim = TrimRange(
            inTime: CMTime(seconds: 0, preferredTimescale: 600),
            outTime: CMTime(seconds: 10, preferredTimescale: 600)
        )
        let controller = PlaybackController(clock: clock, trim: trim, duration: CMTime(seconds: 10, preferredTimescale: 600))

        controller.play()
        XCTAssertTrue(controller.isPlaying)

        clock.advance(by: 0.5)
        XCTAssertEqual(CMTimeGetSeconds(controller.currentTime), 0.5, accuracy: 0.005)

        clock.advance(by: 0.25)
        XCTAssertEqual(CMTimeGetSeconds(controller.currentTime), 0.75, accuracy: 0.005)
    }

    func test_pause_stopsTimeAdvancement() {
        let clock = ManualPlaybackClock()
        let trim = TrimRange(
            inTime: CMTime(seconds: 0, preferredTimescale: 600),
            outTime: CMTime(seconds: 10, preferredTimescale: 600)
        )
        let controller = PlaybackController(clock: clock, trim: trim, duration: CMTime(seconds: 10, preferredTimescale: 600))

        controller.play()
        clock.advance(by: 0.5)
        controller.pause()

        clock.advance(by: 1.0)
        XCTAssertEqual(CMTimeGetSeconds(controller.currentTime), 0.5, accuracy: 0.005)
    }

    func test_seek_clampsToTrimRange() {
        let clock = ManualPlaybackClock()
        let trim = TrimRange(
            inTime: CMTime(seconds: 2, preferredTimescale: 600),
            outTime: CMTime(seconds: 8, preferredTimescale: 600)
        )
        let controller = PlaybackController(clock: clock, trim: trim, duration: CMTime(seconds: 10, preferredTimescale: 600))

        controller.seek(to: CMTime(seconds: 0, preferredTimescale: 600))
        XCTAssertEqual(CMTimeGetSeconds(controller.currentTime), 2.0, accuracy: 0.001)

        controller.seek(to: CMTime(seconds: 9, preferredTimescale: 600))
        XCTAssertEqual(CMTimeGetSeconds(controller.currentTime), 8.0, accuracy: 0.001)

        controller.seek(to: CMTime(seconds: 5, preferredTimescale: 600))
        XCTAssertEqual(CMTimeGetSeconds(controller.currentTime), 5.0, accuracy: 0.001)
    }

    func test_playing_autoPausesAtTrimOut() {
        let clock = ManualPlaybackClock()
        let trim = TrimRange(
            inTime: CMTime(seconds: 0, preferredTimescale: 600),
            outTime: CMTime(seconds: 1, preferredTimescale: 600)
        )
        let controller = PlaybackController(clock: clock, trim: trim, duration: CMTime(seconds: 10, preferredTimescale: 600))

        controller.play()
        clock.advance(by: 2.0)

        XCTAssertFalse(controller.isPlaying)
        XCTAssertEqual(CMTimeGetSeconds(controller.currentTime), 1.0, accuracy: 0.001)
    }

    func test_togglePlay_flipsState() {
        let clock = ManualPlaybackClock()
        let controller = PlaybackController(
            clock: clock,
            trim: .zeroToOneSecond,
            duration: CMTime(seconds: 1, preferredTimescale: 600)
        )
        XCTAssertFalse(controller.isPlaying)
        controller.togglePlay()
        XCTAssertTrue(controller.isPlaying)
        controller.togglePlay()
        XCTAssertFalse(controller.isPlaying)
    }

    func test_updatingTrim_clampsCurrentTimeIfOutside() {
        let clock = ManualPlaybackClock()
        let trim = TrimRange(
            inTime: CMTime(seconds: 0, preferredTimescale: 600),
            outTime: CMTime(seconds: 10, preferredTimescale: 600)
        )
        let controller = PlaybackController(clock: clock, trim: trim, duration: CMTime(seconds: 10, preferredTimescale: 600))
        controller.seek(to: CMTime(seconds: 5, preferredTimescale: 600))

        controller.updateTrim(TrimRange(
            inTime: CMTime(seconds: 7, preferredTimescale: 600),
            outTime: CMTime(seconds: 9, preferredTimescale: 600)
        ))
        XCTAssertEqual(CMTimeGetSeconds(controller.currentTime), 7.0, accuracy: 0.001)
    }
}
