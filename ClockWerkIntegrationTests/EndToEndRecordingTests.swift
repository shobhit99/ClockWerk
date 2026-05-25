import XCTest
import AVFoundation
@preconcurrency import ScreenCaptureKit
import CoreMedia
@testable import ClockWerk

@MainActor
final class EndToEndRecordingTests: XCTestCase {
    func test_recordsTwoSecondsAndProducesPlayableMov() async throws {
        try XCTSkipUnless(CGPreflightScreenCaptureAccess(), "Screen Recording permission required")

        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("E2E-\(UUID()).screenstudio")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let display = try XCTUnwrap(content.displays.first)

        let screen = ScreenCaptureSource(target: .display(display), captureSystemAudio: false)
        let mic = MicCaptureSource(deviceUID: nil)
        let cursor = CursorCaptureSource(tap: CGEventTapMouseEventTap())
        let movie = AVAssetWriterMovieWriter(outputURL: BundleLayout.movie(in: tmp))
        let writer = BundleWriter(
            bundleURL: tmp,
            movieWriter: movie,
            sourceInfo: .display(displayId: UInt32(display.displayID), displayName: "Test"),
            video: .init(width: display.width * 2, height: display.height * 2, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "default", sampleRateHz: 48_000, channelCount: 1)
        )

        try await writer.start()
        let session = RecordingSession()
        try await session.prepare(screen: screen, mic: mic, cursor: cursor)
        try await session.start()
        await writer.startSession(at: CMClockGetTime(CMClockGetHostTimeClock()))

        let videoSamples = screen.videoSamples
        let micSamples = await mic.samples
        let consumers: [Task<Void, Never>] = [
            Task.detached {
                for await frame in videoSamples { _ = await writer.append(video: frame) }
            },
            Task.detached {
                for await buf in micSamples { _ = await writer.append(mic: buf) }
            }
        ]

        try await Task.sleep(nanoseconds: 2_000_000_000)
        await session.stop()
        for c in consumers { c.cancel() }
        _ = try await writer.finalize(durationMs: 2000)

        let asset = AVAsset(url: BundleLayout.movie(in: tmp))
        let duration = try await asset.load(.duration)
        XCTAssertGreaterThan(CMTimeGetSeconds(duration), 1.5)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        XCTAssertGreaterThanOrEqual(videoTracks.count, 1)
    }
}
