import XCTest
import CoreMedia
@testable import ClockWerk

actor SlowFakeMovieWriter: MovieWriter {
    var appendCount: Int = 0
    var droppedCount: Int = 0
    var sleepNanos: UInt64
    let outputURL: URL = URL(fileURLWithPath: "/dev/null")

    init(sleepNanos: UInt64) { self.sleepNanos = sleepNanos }

    func start(videoSettings: [String : any Sendable], audioSettings: [String : any Sendable]) async throws {}
    func startSession(atSourceTime time: CMTime) async {}

    func append(_ buffer: CMSampleBuffer, to track: MovieWriterTrack) async -> Bool {
        // Drop every other video append to simulate back-pressure
        appendCount += 1
        if track == .video && appendCount.isMultiple(of: 2) {
            droppedCount += 1
            return false
        }
        try? await Task.sleep(nanoseconds: sleepNanos)
        return true
    }
    func finish(track: MovieWriterTrack) async {}
    func finalize() async throws -> URL { outputURL }
}

@MainActor
final class BackpressureTests: XCTestCase {
    func test_writerDropsAreCountedAndExposedInDiagnostics() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("BP-\(UUID()).screenstudio")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let slow = SlowFakeMovieWriter(sleepNanos: 0)
        let writer = BundleWriter(
            bundleURL: tmp,
            movieWriter: slow,
            sourceInfo: .display(displayId: 1, displayName: "X"),
            video: .init(width: 100, height: 100, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "x", sampleRateHz: 48_000, channelCount: 1)
        )

        try await writer.start()
        await writer.startSession(at: .zero)

        for _ in 0..<20 {
            let sample = try makeDummyVideoSample()
            _ = await writer.append(video: sample)
        }

        _ = try await writer.finalize(durationMs: 100)
        let m = try Metadata.decoder.decode(Metadata.self, from: try Data(contentsOf: BundleLayout.metadata(in: tmp)))
        XCTAssertEqual(m.diagnostics.droppedVideoFrames, 10)
    }

    private func makeDummyVideoSample() throws -> CMSampleBuffer {
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreate(allocator: nil, codecType: kCMVideoCodecType_H264, width: 16, height: 16, extensions: nil, formatDescriptionOut: &format)
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 60), presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        CMSampleBufferCreate(allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: format, sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sample)
        return sample!
    }
}
