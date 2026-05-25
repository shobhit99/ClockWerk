import XCTest
import CoreMedia
@testable import ClockWerk

@MainActor
final class CanvasTests: XCTestCase {

    private func makeRecording() -> Recording {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("fixture.clockwerk")
        let metadata = Metadata(
            schemaVersion: 1,
            appVersion: "0.1.0",
            createdAt: Date(),
            durationMs: 5_000,
            sourceInfo: .display(displayId: 1, displayName: "T"),
            video: .init(width: 1920, height: 1080, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "x", sampleRateHz: 48_000, channelCount: 1),
            diagnostics: .init(droppedVideoFrames: 0, droppedMicBuffers: 0, droppedSystemAudioBuffers: 0, micDisconnectedAtMs: nil, cursorTapDisabledCount: 0)
        )
        return Recording(
            bundleURL: url, metadata: metadata,
            videoURL: url.appendingPathComponent("recording.mov"),
            micAudioURL: nil, systemAudioURL: nil,
            cursorURL: url.appendingPathComponent("cursor.jsonl"),
            cursorEvents: []
        )
    }

    func test_canvas_build_producesBackgroundThenVideoNode() {
        let project = Project(trim: .zeroToOneSecond)
        let canvas = Canvas.build(from: project, recording: makeRecording(), videoFrame: nil)
        XCTAssertEqual(canvas.nodes.count, 2)
        XCTAssertTrue(canvas.nodes[0] is BackgroundNode)
        XCTAssertTrue(canvas.nodes[1] is VideoNode)
    }

    func test_canvas_backgroundNode_reflectsProjectBackgroundStyle() {
        var project = Project(trim: .zeroToOneSecond)
        project.background = .color(r: 0.5, g: 0.5, b: 0.5, a: 1)
        let canvas = Canvas.build(from: project, recording: makeRecording(), videoFrame: nil)
        guard let bg = canvas.nodes[0] as? BackgroundNode else { return XCTFail("expected BackgroundNode") }
        if case .color(let r, _, _, _) = bg.style {
            XCTAssertEqual(r, 0.5, accuracy: 0.0001)
        } else {
            XCTFail("expected .color")
        }
    }

    func test_canvas_videoNode_inheritsPaddingAndCornerRadius() {
        var project = Project(trim: .zeroToOneSecond)
        project.padding = 0.10
        project.cornerRadius = 20
        let canvas = Canvas.build(from: project, recording: makeRecording(), videoFrame: nil)
        guard let video = canvas.nodes[1] as? VideoNode else { return XCTFail("expected VideoNode") }
        XCTAssertEqual(video.padding, 0.10, accuracy: 0.0001)
        XCTAssertEqual(video.cornerRadius, 20, accuracy: 0.0001)
    }

    func test_canvas_videoNode_withNilFrame_isStillPresent() {
        let project = Project(trim: .zeroToOneSecond)
        let canvas = Canvas.build(from: project, recording: makeRecording(), videoFrame: nil)
        let video = canvas.nodes[1] as? VideoNode
        XCTAssertNotNil(video)
        XCTAssertNil(video?.frame)
    }
}
