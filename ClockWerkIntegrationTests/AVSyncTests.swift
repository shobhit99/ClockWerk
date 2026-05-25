import XCTest
import AVFoundation
@preconcurrency import ScreenCaptureKit
import CoreMedia
@testable import ClockWerk

@MainActor
final class AVSyncTests: XCTestCase {
    func test_systemAudioSyncsToVideoStart() async throws {
        try XCTSkipUnless(CGPreflightScreenCaptureAccess(), "Screen Recording permission required")

        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("Sync-\(UUID()).screenstudio")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let display = try XCTUnwrap(content.displays.first)

        let screen = ScreenCaptureSource(target: .display(display), captureSystemAudio: true)
        let mic = MicCaptureSource(deviceUID: nil)
        let cursor = CursorCaptureSource(tap: CGEventTapMouseEventTap())
        let movie = AVAssetWriterMovieWriter(outputURL: BundleLayout.movie(in: tmp))
        let writer = BundleWriter(
            bundleURL: tmp, movieWriter: movie,
            sourceInfo: .display(displayId: UInt32(display.displayID), displayName: "Test"),
            video: .init(width: display.width, height: display.height, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "default", sampleRateHz: 48_000, channelCount: 2)
        )

        try await writer.start()
        let session = RecordingSession()
        try await session.prepare(screen: screen, mic: mic, cursor: cursor)
        try await session.start()
        await writer.startSession(at: CMClockGetTime(CMClockGetHostTimeClock()))

        let videoSamples = screen.videoSamples
        let sysAudioSamples = screen.systemAudioSamples
        let consumers: [Task<Void, Never>] = [
            Task.detached {
                for await f in videoSamples { _ = await writer.append(video: f) }
            },
            Task.detached {
                for await b in sysAudioSamples { _ = await writer.append(systemAudio: b) }
            }
        ]

        // Play a 1kHz tone via AVAudioEngine while recording
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        let format = engine.outputNode.inputFormat(forBus: 0)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        let buf = makeToneBuffer(format: format, frequency: 1000, seconds: 5)
        try engine.start()
        player.scheduleBuffer(buf, at: nil, options: .loops, completionHandler: nil)
        player.play()

        try await Task.sleep(nanoseconds: 5_000_000_000)

        player.stop()
        engine.stop()
        await session.stop()
        for c in consumers { c.cancel() }
        _ = try await writer.finalize(durationMs: 5000)

        let asset = AVAsset(url: BundleLayout.movie(in: tmp))
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertGreaterThanOrEqual(audioTracks.count, 1, "expected at least system audio track")
        let firstVideoTime = try await videoTracks[0].load(.timeRange).start
        let firstAudioTime = try await audioTracks[0].load(.timeRange).start
        let deltaFrames = abs(CMTimeGetSeconds(firstVideoTime) - CMTimeGetSeconds(firstAudioTime)) * 60.0
        XCTAssertLessThan(deltaFrames, 1.5, "audio/video start time off by more than 1 frame")
    }

    private func makeToneBuffer(format: AVAudioFormat, frequency: Double, seconds: Double) -> AVAudioPCMBuffer {
        let frameCount = AVAudioFrameCount(format.sampleRate * seconds)
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buf.frameLength = frameCount
        let channels = Int(format.channelCount)
        let twoPi = 2.0 * .pi
        for channel in 0..<channels {
            let data = buf.floatChannelData![channel]
            for i in 0..<Int(frameCount) {
                data[i] = Float(sin(twoPi * frequency * Double(i) / format.sampleRate) * 0.3)
            }
        }
        return buf
    }
}
