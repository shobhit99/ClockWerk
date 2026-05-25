import XCTest
import CoreMedia
@testable import ClockWerk

final class BundleWriterTests: XCTestCase {
    var tmpDir: URL!

    override func setUp() async throws {
        try await super.setUp()
        tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("BundleWriterTests-\(UUID())")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tmpDir)
        try await super.tearDown()
    }

    func test_finalizeWritesMetadataAndCursorFiles() async throws {
        let bundleURL = tmpDir.appendingPathComponent("R.screenstudio")
        let fake = FakeMovieWriter(outputURL: BundleLayout.movie(in: bundleURL))
        let writer = BundleWriter(
            bundleURL: bundleURL,
            movieWriter: fake,
            sourceInfo: .display(displayId: 1, displayName: "Test"),
            video: .init(width: 1920, height: 1080, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "x", sampleRateHz: 48_000, channelCount: 1)
        )

        try await writer.start()
        await writer.startSession(at: CMTime(value: 1000, timescale: 1000))
        let ok = await writer.append(cursor: .move(x: 1, y: 2, t: 0.5))
        XCTAssertTrue(ok)
        _ = try await writer.finalize(durationMs: 500)

        let metadataData = try Data(contentsOf: BundleLayout.metadata(in: bundleURL))
        let metadata = try Metadata.decoder.decode(Metadata.self, from: metadataData)
        XCTAssertEqual(metadata.schemaVersion, 1)
        XCTAssertEqual(metadata.durationMs, 500)
        if case .display(let id, _) = metadata.sourceInfo {
            XCTAssertEqual(id, 1)
        } else {
            XCTFail("expected .display")
        }

        let cursorLines = try String(contentsOf: BundleLayout.cursor(in: bundleURL), encoding: .utf8)
            .split(separator: "\n")
        XCTAssertEqual(cursorLines.count, 1)
        XCTAssertTrue(cursorLines.first!.contains("\"kind\":\"move\""))
    }

    func test_appendVideoForwardsToMovieWriter() async throws {
        let bundleURL = tmpDir.appendingPathComponent("R.screenstudio")
        let fake = FakeMovieWriter(outputURL: BundleLayout.movie(in: bundleURL))
        let writer = BundleWriter(
            bundleURL: bundleURL,
            movieWriter: fake,
            sourceInfo: .display(displayId: 1, displayName: "Test"),
            video: .init(width: 1920, height: 1080, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "x", sampleRateHz: 48_000, channelCount: 1)
        )
        try await writer.start()
        await writer.startSession(at: .zero)

        let sample = try makeEmptySampleBuffer()
        let ok = await writer.append(video: sample)
        XCTAssertTrue(ok)

        let events = await fake.events
        XCTAssertTrue(events.contains(.append(.video, droppedReturning: true)))
    }

    func test_appendVideoCountsDropsWhenWriterRefuses() async throws {
        let bundleURL = tmpDir.appendingPathComponent("R.screenstudio")
        let fake = FakeMovieWriter(outputURL: BundleLayout.movie(in: bundleURL))
        await fake.setNextAppendReturns(false)

        let writer = BundleWriter(
            bundleURL: bundleURL,
            movieWriter: fake,
            sourceInfo: .display(displayId: 1, displayName: "Test"),
            video: .init(width: 1920, height: 1080, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "x", sampleRateHz: 48_000, channelCount: 1)
        )
        try await writer.start()
        await writer.startSession(at: .zero)

        let sample = try makeEmptySampleBuffer()
        _ = await writer.append(video: sample)
        let sample2 = try makeEmptySampleBuffer()
        _ = await writer.append(video: sample2)

        _ = try await writer.finalize(durationMs: 0)
        let metadataData = try Data(contentsOf: BundleLayout.metadata(in: bundleURL))
        let metadata = try Metadata.decoder.decode(Metadata.self, from: metadataData)
        XCTAssertEqual(metadata.diagnostics.droppedVideoFrames, 2)
    }

    private func makeEmptySampleBuffer() throws -> CMSampleBuffer {
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreate(
            allocator: nil,
            codecType: kCMVideoCodecType_H264,
            width: 16, height: 16,
            extensions: nil,
            formatDescriptionOut: &format
        )
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 60),
            presentationTimeStamp: .zero,
            decodeTimeStamp: .invalid
        )
        var sample: CMSampleBuffer?
        CMSampleBufferCreate(
            allocator: nil,
            dataBuffer: nil,
            dataReady: false,
            makeDataReadyCallback: nil,
            refcon: nil,
            formatDescription: format,
            sampleCount: 1,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleSizeEntryCount: 0,
            sampleSizeArray: nil,
            sampleBufferOut: &sample
        )
        return sample!
    }
}
