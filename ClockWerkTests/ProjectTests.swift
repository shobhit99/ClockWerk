import XCTest
import CoreMedia
import CoreGraphics
@testable import ClockWerk

final class ProjectTests: XCTestCase {

    // MARK: - Round-trip

    func test_defaultProject_roundTripsThroughJSON() throws {
        let original = Project(
            trim: TrimRange(
                inTime: CMTime(seconds: 0, preferredTimescale: 600),
                outTime: CMTime(seconds: 10, preferredTimescale: 600)
            )
        )
        let data = try Project.encoder.encode(original)
        let decoded = try Project.decoder.decode(Project.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    func test_customizedProject_roundTrips() throws {
        var p = Project(
            trim: TrimRange(
                inTime: CMTime(seconds: 1, preferredTimescale: 600),
                outTime: CMTime(seconds: 9, preferredTimescale: 600)
            )
        )
        p.background = .color(r: 0.1, g: 0.2, b: 0.3, a: 1.0)
        p.backgroundBlur = 0.5
        p.padding = 0.15
        p.cornerRadius = 24
        p.shadow = ShadowStyle(enabled: true, radius: 32, opacity: 0.5)
        p.audio = AudioMix(micVolume: 0.8, micMuted: false, systemVolume: 1.2, systemMuted: false)

        let data = try Project.encoder.encode(p)
        let decoded = try Project.decoder.decode(Project.self, from: data)
        XCTAssertEqual(decoded, p)
    }

    // MARK: - BackgroundStyle cases

    func test_backgroundStyle_wallpaper_roundTrips() throws {
        var p = Project(trim: .zeroToOneSecond)
        p.background = .wallpaper(id: "wallpaper.cosmic")
        let data = try Project.encoder.encode(p)
        let decoded = try Project.decoder.decode(Project.self, from: data)
        XCTAssertEqual(decoded.background, .wallpaper(id: "wallpaper.cosmic"))
    }

    func test_backgroundStyle_gradient_roundTrips() throws {
        var p = Project(trim: .zeroToOneSecond)
        p.background = .gradient(id: "gradient.sunset")
        let data = try Project.encoder.encode(p)
        let decoded = try Project.decoder.decode(Project.self, from: data)
        XCTAssertEqual(decoded.background, .gradient(id: "gradient.sunset"))
    }

    func test_backgroundStyle_color_roundTrips() throws {
        var p = Project(trim: .zeroToOneSecond)
        p.background = .color(r: 0.5, g: 0.25, b: 0.75, a: 0.9)
        let data = try Project.encoder.encode(p)
        let decoded = try Project.decoder.decode(Project.self, from: data)
        XCTAssertEqual(decoded.background, .color(r: 0.5, g: 0.25, b: 0.75, a: 0.9))
    }

    func test_backgroundStyle_image_roundTrips() throws {
        let bookmarkData = Data([0x01, 0x02, 0x03, 0x04, 0x05])
        var p = Project(trim: .zeroToOneSecond)
        p.background = .image(bookmarkData: bookmarkData)
        let data = try Project.encoder.encode(p)
        let decoded = try Project.decoder.decode(Project.self, from: data)
        XCTAssertEqual(decoded.background, .image(bookmarkData: bookmarkData))
    }

    func test_backgroundStyle_none_roundTrips() throws {
        var p = Project(trim: .zeroToOneSecond)
        p.background = .none
        let data = try Project.encoder.encode(p)
        let decoded = try Project.decoder.decode(Project.self, from: data)
        XCTAssertEqual(decoded.background, .none)
    }

    // MARK: - Forward-compat

    func test_decodingExtraFields_isIgnored() throws {
        let json = """
        {
          "trim": {"in_seconds": 0, "out_seconds": 1, "timescale": 600},
          "canvas_aspect": "ratio_16_9",
          "background": {"kind": "none"},
          "background_blur": 0,
          "padding": 0.08,
          "corner_radius": 12,
          "shadow": {"enabled": true, "radius": 24, "opacity": 0.35},
          "audio": {"mic_volume": 1, "mic_muted": false, "system_volume": 1, "system_muted": false},
          "unknown_future_field": "ignore me",
          "another_unknown": 42
        }
        """.data(using: .utf8)!

        XCTAssertNoThrow(try Project.decoder.decode(Project.self, from: json))
    }

    // MARK: - TrimRange

    func test_trimRange_validation_inMustBeBeforeOut() {
        let valid = TrimRange(
            inTime: CMTime(seconds: 0, preferredTimescale: 600),
            outTime: CMTime(seconds: 5, preferredTimescale: 600)
        )
        XCTAssertTrue(valid.isValid)

        let invalid = TrimRange(
            inTime: CMTime(seconds: 5, preferredTimescale: 600),
            outTime: CMTime(seconds: 3, preferredTimescale: 600)
        )
        XCTAssertFalse(invalid.isValid)

        let equal = TrimRange(
            inTime: CMTime(seconds: 3, preferredTimescale: 600),
            outTime: CMTime(seconds: 3, preferredTimescale: 600)
        )
        XCTAssertFalse(equal.isValid)
    }

    func test_trimRange_duration() {
        let trim = TrimRange(
            inTime: CMTime(seconds: 1, preferredTimescale: 600),
            outTime: CMTime(seconds: 5, preferredTimescale: 600)
        )
        XCTAssertEqual(CMTimeGetSeconds(trim.duration), 4)
    }

    func test_trimRange_clampedToBounds() {
        let bounded = TrimRange.clamped(
            inTime: CMTime(seconds: -1, preferredTimescale: 600),
            outTime: CMTime(seconds: 100, preferredTimescale: 600),
            duration: CMTime(seconds: 10, preferredTimescale: 600)
        )
        XCTAssertEqual(CMTimeGetSeconds(bounded.inTime), 0)
        XCTAssertEqual(CMTimeGetSeconds(bounded.outTime), 10)
    }

    func test_trimRange_enforcesMinimumOneSecondClip() {
        let trim = TrimRange.clamped(
            inTime: CMTime(seconds: 5, preferredTimescale: 600),
            outTime: CMTime(seconds: 5.5, preferredTimescale: 600),
            duration: CMTime(seconds: 10, preferredTimescale: 600)
        )
        XCTAssertGreaterThanOrEqual(CMTimeGetSeconds(trim.duration), 1.0 - 0.001)
    }

    // MARK: - AudioMix

    func test_audioMix_clampsVolumeToRange() {
        let mix = AudioMix(
            micVolume: -0.5,
            micMuted: false,
            systemVolume: 2.5,
            systemMuted: false
        )
        XCTAssertEqual(mix.micVolume, 0)
        XCTAssertEqual(mix.systemVolume, 1.5)
    }

    func test_audioMix_effectiveVolume_zeroWhenMuted() {
        let mix = AudioMix(
            micVolume: 0.8,
            micMuted: true,
            systemVolume: 1.0,
            systemMuted: false
        )
        XCTAssertEqual(mix.effectiveMicVolume, 0)
        XCTAssertEqual(mix.effectiveSystemVolume, 1.0)
    }
}

extension ProjectTests {
    func test_defaultProject_hasEmptyZoomBlocks_andAutoDetectionFlagFalse() {
        let project = Project(trim: .zeroToOneSecond)
        XCTAssertEqual(project.zoomBlocks.count, 0)
        XCTAssertFalse(project.zoomAutoDetectionRun)
    }

    func test_zoomBlocks_roundTripThroughJSON() throws {
        var project = Project(trim: .zeroToOneSecond)
        let block = ZoomBlock(
            id: UUID(),
            startTime: CMTime(seconds: 0.5, preferredTimescale: 600),
            endTime: CMTime(seconds: 1.5, preferredTimescale: 600),
            easeInDuration: CMTime(seconds: 0.3, preferredTimescale: 600),
            easeOutDuration: CMTime(seconds: 0.5, preferredTimescale: 600),
            zoomLevel: 2.5,
            focusKeyframes: [FocusKeyframe(
                time: CMTime(seconds: 0.5, preferredTimescale: 600),
                point: CGPoint(x: 0.4, y: 0.6)
            )],
            source: .manual
        )
        project.zoomBlocks = [block]
        project.zoomAutoDetectionRun = true

        let data = try Project.encoder.encode(project)
        let decoded = try Project.decoder.decode(Project.self, from: data)

        XCTAssertEqual(decoded.zoomBlocks.count, 1)
        XCTAssertEqual(decoded.zoomBlocks[0].id, block.id)
        XCTAssertEqual(decoded.zoomBlocks[0].zoomLevel, 2.5, accuracy: 0.0001)
        XCTAssertTrue(decoded.zoomAutoDetectionRun)
    }

    func test_decodingOldProjectWithoutZoomFields_defaultsCleanly() throws {
        let json = """
        {
          "trim": {"in_seconds": 0, "out_seconds": 5, "timescale": 600},
          "canvas_aspect": "ratio_16_9",
          "background": {"kind": "none"},
          "background_blur": 0,
          "padding": 0.08,
          "corner_radius": 12,
          "shadow": {"enabled": true, "radius": 24, "opacity": 0.35},
          "audio": {"mic_volume": 1, "mic_muted": false, "system_volume": 1, "system_muted": false}
        }
        """.data(using: .utf8)!

        let decoded = try Project.decoder.decode(Project.self, from: json)
        XCTAssertEqual(decoded.zoomBlocks, [])
        XCTAssertFalse(decoded.zoomAutoDetectionRun)
    }
}
