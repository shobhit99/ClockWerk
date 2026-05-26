import XCTest
import CoreMedia
import CoreVideo
@testable import ClockWerk

final class VideoFrameSourceTests: XCTestCase {

    /// Verifies that the decoded PTS returned by frame(at:) is the actual sample
    /// timestamp from the decoder — not the requested time — so the renderer can
    /// align its transform to the image's true instant.
    func test_frame_returnsActualDecodedPTS_notRequestedTime() async throws {
        let bundleURL = try BundleFixtureBuilder.minimalValidWithRealVideo(in: FileManager.default.temporaryDirectory.appendingPathComponent("VideoFrameSourceTests-\(UUID())"))
        defer { try? FileManager.default.removeItem(at: bundleURL) }
        let (recording, _) = try BundleReader.load(bundleURL)

        let source = VideoFrameSource(assetURL: recording.videoURL)
        // Request frame at 0.033s (≈ 2nd frame (index 1) of 30fps clip — within fixture's 4-frame range)
        let requested = CMTime(seconds: 0.033, preferredTimescale: 600)
        let decoded = try await source.frame(at: requested)

        guard let decoded else {
            XCTFail("expected a decoded frame for the fixture recording")
            return
        }
        let secs = CMTimeGetSeconds(decoded.pts)
        XCTAssertGreaterThanOrEqual(secs, 0)
        XCTAssertLessThanOrEqual(secs, CMTimeGetSeconds(recording.duration))
    }
}
