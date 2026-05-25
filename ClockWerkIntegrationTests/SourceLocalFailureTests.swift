import XCTest
import CoreMedia
@testable import ClockWerk

actor MinimalMovieWriter: MovieWriter {
    let outputURL: URL
    init(outputURL: URL) { self.outputURL = outputURL }
    func start(videoSettings: [String : any Sendable], audioSettings: [String : any Sendable]) async throws {}
    func startSession(atSourceTime time: CMTime) async {}
    func append(_ buffer: CMSampleBuffer, to track: MovieWriterTrack) async -> Bool { true }
    func finish(track: MovieWriterTrack) async {}
    func finalize() async throws -> URL { outputURL }
}

@MainActor
final class SourceLocalFailureTests: XCTestCase {
    func test_micDisconnectIsRecordedInMetadata() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("SLF-\(UUID()).screenstudio")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let fake = MinimalMovieWriter(outputURL: BundleLayout.movie(in: tmp))
        let writer = BundleWriter(
            bundleURL: tmp, movieWriter: fake,
            sourceInfo: .display(displayId: 1, displayName: "X"),
            video: .init(width: 100, height: 100, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "x", sampleRateHz: 48_000, channelCount: 1)
        )
        try await writer.start()
        await writer.startSession(at: .zero)
        await writer.recordMicDisconnected(atMs: 2_500)

        _ = try await writer.finalize(durationMs: 5_000)

        let m = try Metadata.decoder.decode(Metadata.self, from: try Data(contentsOf: BundleLayout.metadata(in: tmp)))
        XCTAssertEqual(m.diagnostics.micDisconnectedAtMs, 2_500)
    }

    func test_cursorTapDisabledIsCounted() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("CT-\(UUID()).screenstudio")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let fake = MinimalMovieWriter(outputURL: BundleLayout.movie(in: tmp))
        let writer = BundleWriter(
            bundleURL: tmp, movieWriter: fake,
            sourceInfo: .display(displayId: 1, displayName: "X"),
            video: .init(width: 100, height: 100, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "x", sampleRateHz: 48_000, channelCount: 1)
        )
        try await writer.start()
        await writer.startSession(at: .zero)
        await writer.recordCursorTapDisabled()
        await writer.recordCursorTapDisabled()
        _ = try await writer.finalize(durationMs: 5_000)

        let m = try Metadata.decoder.decode(Metadata.self, from: try Data(contentsOf: BundleLayout.metadata(in: tmp)))
        XCTAssertEqual(m.diagnostics.cursorTapDisabledCount, 2)
    }
}
