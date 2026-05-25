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
        let fakeMic = FakeAudioFileWriter()
        let fakeSys = FakeAudioFileWriter()
        let writer = BundleWriter(
            bundleURL: bundleURL,
            movieWriter: fake,
            sourceInfo: .display(displayId: 1, displayName: "Test"),
            video: .init(width: 1920, height: 1080, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "x", sampleRateHz: 48_000, channelCount: 1),
            micFileWriterOverride: fakeMic,
            systemAudioFileWriterOverride: fakeSys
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

        // No audio samples were appended so neither audio file should be present.
        XCTAssertFalse(metadata.audio.micFilePresent)
        XCTAssertFalse(metadata.audio.systemAudioFilePresent)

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
            audio: .init(micDeviceUID: "x", sampleRateHz: 48_000, channelCount: 1),
            micFileWriterOverride: FakeAudioFileWriter(),
            systemAudioFileWriterOverride: FakeAudioFileWriter()
        )
        try await writer.start()
        await writer.startSession(at: .zero)

        let sample = try makeEmptyVideoSampleBuffer()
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
            audio: .init(micDeviceUID: "x", sampleRateHz: 48_000, channelCount: 1),
            micFileWriterOverride: FakeAudioFileWriter(),
            systemAudioFileWriterOverride: FakeAudioFileWriter()
        )
        try await writer.start()
        await writer.startSession(at: .zero)

        let sample = try makeEmptyVideoSampleBuffer()
        _ = await writer.append(video: sample)
        let sample2 = try makeEmptyVideoSampleBuffer()
        _ = await writer.append(video: sample2)

        _ = try await writer.finalize(durationMs: 0)
        let metadataData = try Data(contentsOf: BundleLayout.metadata(in: bundleURL))
        let metadata = try Metadata.decoder.decode(Metadata.self, from: metadataData)
        XCTAssertEqual(metadata.diagnostics.droppedVideoFrames, 2)
    }

    // MARK: - Audio routing tests

    func test_audioWritersAreStartedOnBundleWriterStart() async throws {
        let bundleURL = tmpDir.appendingPathComponent("R.screenstudio")
        let fakeMic = FakeAudioFileWriter()
        let fakeSys = FakeAudioFileWriter()
        let writer = BundleWriter(
            bundleURL: bundleURL,
            movieWriter: FakeMovieWriter(outputURL: BundleLayout.movie(in: bundleURL)),
            sourceInfo: .display(displayId: 1, displayName: "Test"),
            video: .init(width: 1920, height: 1080, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "x", sampleRateHz: 48_000, channelCount: 1),
            micFileWriterOverride: fakeMic,
            systemAudioFileWriterOverride: fakeSys
        )

        try await writer.start()

        let micEvents = await fakeMic.events
        let sysEvents = await fakeSys.events
        XCTAssertTrue(micEvents.contains(.start), "mic writer should have been started")
        XCTAssertTrue(sysEvents.contains(.start), "system audio writer should have been started")
    }

    func test_appendMicRouteToAudioWriter_notMovieWriter() async throws {
        let bundleURL = tmpDir.appendingPathComponent("R.screenstudio")
        let fakeMovie = FakeMovieWriter(outputURL: BundleLayout.movie(in: bundleURL))
        let fakeMic = FakeAudioFileWriter()
        let fakeSys = FakeAudioFileWriter()
        let writer = BundleWriter(
            bundleURL: bundleURL,
            movieWriter: fakeMovie,
            sourceInfo: .display(displayId: 1, displayName: "Test"),
            video: .init(width: 1920, height: 1080, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "x", sampleRateHz: 48_000, channelCount: 1),
            micFileWriterOverride: fakeMic,
            systemAudioFileWriterOverride: fakeSys
        )
        try await writer.start()

        let sample = try makeEmptyVideoSampleBuffer()
        _ = await writer.append(mic: sample)

        let micEvents = await fakeMic.events
        XCTAssertTrue(
            micEvents.contains(.append(droppedReturning: true)),
            "mic buffer should reach the mic audio file writer"
        )

        // Movie writer should NOT have received any audio track append.
        let movieEvents = await fakeMovie.events
        let audioAppends = movieEvents.filter {
            if case .append(let track, _) = $0 { return track == .mic || track == .systemAudio }
            return false
        }
        XCTAssertTrue(audioAppends.isEmpty, "movie writer should not receive audio samples")
    }

    func test_appendSystemAudioRouteToAudioWriter_notMovieWriter() async throws {
        let bundleURL = tmpDir.appendingPathComponent("R.screenstudio")
        let fakeMovie = FakeMovieWriter(outputURL: BundleLayout.movie(in: bundleURL))
        let fakeMic = FakeAudioFileWriter()
        let fakeSys = FakeAudioFileWriter()
        let writer = BundleWriter(
            bundleURL: bundleURL,
            movieWriter: fakeMovie,
            sourceInfo: .display(displayId: 1, displayName: "Test"),
            video: .init(width: 1920, height: 1080, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "x", sampleRateHz: 48_000, channelCount: 1),
            micFileWriterOverride: fakeMic,
            systemAudioFileWriterOverride: fakeSys
        )
        try await writer.start()

        let sample = try makeEmptyVideoSampleBuffer()
        _ = await writer.append(systemAudio: sample)

        let sysEvents = await fakeSys.events
        XCTAssertTrue(
            sysEvents.contains(.append(droppedReturning: true)),
            "system audio buffer should reach the system audio file writer"
        )

        let movieEvents = await fakeMovie.events
        let audioAppends = movieEvents.filter {
            if case .append(let track, _) = $0 { return track == .mic || track == .systemAudio }
            return false
        }
        XCTAssertTrue(audioAppends.isEmpty, "movie writer should not receive audio samples")
    }

    func test_audioWritersAreFinalizedOnBundleWriterFinalize() async throws {
        let bundleURL = tmpDir.appendingPathComponent("R.screenstudio")
        let fakeMic = FakeAudioFileWriter()
        let fakeSys = FakeAudioFileWriter()
        let writer = BundleWriter(
            bundleURL: bundleURL,
            movieWriter: FakeMovieWriter(outputURL: BundleLayout.movie(in: bundleURL)),
            sourceInfo: .display(displayId: 1, displayName: "Test"),
            video: .init(width: 1920, height: 1080, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "x", sampleRateHz: 48_000, channelCount: 1),
            micFileWriterOverride: fakeMic,
            systemAudioFileWriterOverride: fakeSys
        )
        try await writer.start()
        _ = try await writer.finalize(durationMs: 0)

        let micEvents = await fakeMic.events
        let sysEvents = await fakeSys.events
        XCTAssertTrue(micEvents.contains(.finalize), "mic writer should be finalized")
        XCTAssertTrue(sysEvents.contains(.finalize), "system audio writer should be finalized")
    }

    func test_metadataReflectsAudioFilesPresent() async throws {
        let bundleURL = tmpDir.appendingPathComponent("R.screenstudio")
        let fakeMic = FakeAudioFileWriter()
        await fakeMic.setFinalizeResult(.written(URL(fileURLWithPath: "/tmp/mic.m4a")))
        let fakeSys = FakeAudioFileWriter()
        await fakeSys.setFinalizeResult(.written(URL(fileURLWithPath: "/tmp/system.m4a")))

        let writer = BundleWriter(
            bundleURL: bundleURL,
            movieWriter: FakeMovieWriter(outputURL: BundleLayout.movie(in: bundleURL)),
            sourceInfo: .display(displayId: 1, displayName: "Test"),
            video: .init(width: 1920, height: 1080, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "x", sampleRateHz: 48_000, channelCount: 1),
            micFileWriterOverride: fakeMic,
            systemAudioFileWriterOverride: fakeSys
        )
        try await writer.start()
        _ = try await writer.finalize(durationMs: 100)

        let metadataData = try Data(contentsOf: BundleLayout.metadata(in: bundleURL))
        let metadata = try Metadata.decoder.decode(Metadata.self, from: metadataData)
        XCTAssertTrue(metadata.audio.micFilePresent, "metadata should reflect mic.m4a was written")
        XCTAssertTrue(metadata.audio.systemAudioFilePresent, "metadata should reflect system.m4a was written")
    }

    func test_droppedMicBuffersCountedWhenAudioWriterRefuses() async throws {
        let bundleURL = tmpDir.appendingPathComponent("R.screenstudio")
        let fakeMic = FakeAudioFileWriter()
        await fakeMic.setNextAppendReturns(false)
        let writer = BundleWriter(
            bundleURL: bundleURL,
            movieWriter: FakeMovieWriter(outputURL: BundleLayout.movie(in: bundleURL)),
            sourceInfo: .display(displayId: 1, displayName: "Test"),
            video: .init(width: 1920, height: 1080, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "x", sampleRateHz: 48_000, channelCount: 1),
            micFileWriterOverride: fakeMic,
            systemAudioFileWriterOverride: FakeAudioFileWriter()
        )
        try await writer.start()

        let sample = try makeEmptyVideoSampleBuffer()
        _ = await writer.append(mic: sample)
        _ = await writer.append(mic: sample)

        _ = try await writer.finalize(durationMs: 0)
        let metadataData = try Data(contentsOf: BundleLayout.metadata(in: bundleURL))
        let metadata = try Metadata.decoder.decode(Metadata.self, from: metadataData)
        XCTAssertEqual(metadata.diagnostics.droppedMicBuffers, 2)
    }

    // MARK: - Helpers

    private func makeEmptyVideoSampleBuffer() throws -> CMSampleBuffer {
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
