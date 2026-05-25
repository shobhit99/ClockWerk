import XCTest
@testable import ClockWerk

final class ExportSettingsTests: XCTestCase {

    func test_defaultSettings_are1080pH264At60Fps() {
        let s = ExportSettings(outputURL: URL(fileURLWithPath: "/tmp/x.mp4"))
        XCTAssertEqual(s.resolution.width, 1920)
        XCTAssertEqual(s.resolution.height, 1080)
        XCTAssertEqual(s.fps, 60)
        XCTAssertEqual(s.codec, .h264)
        XCTAssertEqual(s.bitrate, 10_000_000)
        XCTAssertTrue(s.includeAudio)
    }

    func test_codec_avFoundationStringMatchesExpected() {
        XCTAssertEqual(ExportCodec.h264.avFoundationCodecString, "avc1")
        XCTAssertEqual(ExportCodec.hevc.avFoundationCodecString, "hvc1")
    }

    func test_resolutionPreset_1080pAndHevc4K_haveExpectedDimensions() {
        XCTAssertEqual(ExportResolution.hd1080.size, CGSize(width: 1920, height: 1080))
        XCTAssertEqual(ExportResolution.uhd4k.size, CGSize(width: 3840, height: 2160))
        XCTAssertEqual(ExportResolution.hd720.size, CGSize(width: 1280, height: 720))
    }
}
