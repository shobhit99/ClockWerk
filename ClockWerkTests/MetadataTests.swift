import XCTest
@testable import ClockWerk

final class MetadataTests: XCTestCase {
    func test_roundTripsThroughJSON() throws {
        let original = Metadata(
            schemaVersion: 1,
            appVersion: "0.1.0",
            createdAt: Date(timeIntervalSince1970: 1_716_604_929),
            durationMs: 12_450,
            sourceInfo: .display(displayId: 12_345, displayName: "Built-in Retina Display"),
            video: .init(width: 2880, height: 1800, fps: 60, codec: "h264", colorSpace: "Display P3"),
            audio: .init(micDeviceUID: "BuiltInMicrophoneDevice", sampleRateHz: 48_000, channelCount: 1),
            diagnostics: .init(
                droppedVideoFrames: 0,
                droppedMicBuffers: 0,
                droppedSystemAudioBuffers: 0,
                micDisconnectedAtMs: nil,
                cursorTapDisabledCount: 0
            )
        )

        let data = try Metadata.encoder.encode(original)
        let decoded = try Metadata.decoder.decode(Metadata.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    func test_audioFilePresentFieldsRoundTrip() throws {
        var audio = Metadata.Audio(micDeviceUID: "dev", sampleRateHz: 44_100, channelCount: 2)
        audio.micFilePresent = true
        audio.systemAudioFilePresent = false

        let original = Metadata(
            schemaVersion: 1,
            appVersion: "0.1.0",
            createdAt: Date(timeIntervalSince1970: 0),
            durationMs: 1_000,
            sourceInfo: .display(displayId: 1, displayName: "Test"),
            video: .init(width: 1920, height: 1080, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: audio,
            diagnostics: .init(droppedVideoFrames: 0, droppedMicBuffers: 0, droppedSystemAudioBuffers: 0, micDisconnectedAtMs: nil, cursorTapDisabledCount: 0)
        )

        let data = try Metadata.encoder.encode(original)
        let decoded = try Metadata.decoder.decode(Metadata.self, from: data)
        XCTAssertEqual(decoded.audio.micFilePresent, true)
        XCTAssertEqual(decoded.audio.systemAudioFilePresent, false)
        XCTAssertEqual(decoded, original)
    }

    func test_audioFilePresentFieldsInJSONShape() throws {
        var audio = Metadata.Audio(micDeviceUID: "x", sampleRateHz: 48_000, channelCount: 1)
        audio.micFilePresent = true
        audio.systemAudioFilePresent = true
        let m = Metadata(
            schemaVersion: 1,
            appVersion: "0.1.0",
            createdAt: Date(timeIntervalSince1970: 0),
            durationMs: 0,
            sourceInfo: .display(displayId: 1, displayName: "Test"),
            video: .init(width: 1920, height: 1080, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: audio,
            diagnostics: .init(droppedVideoFrames: 0, droppedMicBuffers: 0, droppedSystemAudioBuffers: 0, micDisconnectedAtMs: nil, cursorTapDisabledCount: 0)
        )
        let json = String(data: try Metadata.encoder.encode(m), encoding: .utf8)!
        XCTAssertTrue(json.contains("\"mic_file_present\"") || json.contains("\"mic_file_present\" :"))
        XCTAssertTrue(json.contains("\"system_audio_file_present\"") || json.contains("\"system_audio_file_present\" :"))
    }

    func test_jsonShape_matchesSpec() throws {
        let m = Metadata(
            schemaVersion: 1,
            appVersion: "0.1.0",
            createdAt: Date(timeIntervalSince1970: 0),
            durationMs: 0,
            sourceInfo: .window(windowId: 42, ownerName: "Safari", title: "Apple"),
            video: .init(width: 1920, height: 1080, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "x", sampleRateHz: 48_000, channelCount: 1),
            diagnostics: .init(droppedVideoFrames: 1, droppedMicBuffers: 2, droppedSystemAudioBuffers: 3, micDisconnectedAtMs: 4, cursorTapDisabledCount: 5)
        )
        let json = String(data: try Metadata.encoder.encode(m), encoding: .utf8)!
        XCTAssertTrue(json.contains("\"schema_version\":1") || json.contains("\"schema_version\" : 1"))
        XCTAssertTrue(json.contains("\"source_info\""))
        XCTAssertTrue(json.contains("\"kind\":\"window\"") || json.contains("\"kind\" : \"window\""))
        XCTAssertTrue(json.contains("\"window_id\":42") || json.contains("\"window_id\" : 42"))
        XCTAssertTrue(json.contains("\"dropped_video_frames\":1") || json.contains("\"dropped_video_frames\" : 1"))
    }
}
