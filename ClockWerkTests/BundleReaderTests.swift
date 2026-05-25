import XCTest
import CoreMedia
@testable import ClockWerk

final class BundleReaderTests: XCTestCase {

    var tmpDir: URL!

    override func setUpWithError() throws {
        tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("BundleReaderTests-\(UUID())")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tmpDir)
    }

    func test_loadingValidBundle_returnsRecordingAndDefaultProject() throws {
        let bundleURL = try BundleFixtureBuilder.minimalValid(in: tmpDir)

        let (recording, project) = try BundleReader.load(bundleURL)

        XCTAssertEqual(recording.bundleURL, bundleURL)
        XCTAssertEqual(recording.metadata.schemaVersion, 1)
        XCTAssertEqual(recording.metadata.durationMs, 10_000)
        XCTAssertEqual(recording.videoURL, BundleLayout.movie(in: bundleURL))
        XCTAssertNil(recording.micAudioURL)
        XCTAssertNil(recording.systemAudioURL)
        XCTAssertEqual(recording.cursorEvents.count, 2)

        XCTAssertEqual(project.trim.inTime, CMTime.zero)
        XCTAssertEqual(CMTimeGetSeconds(project.trim.outTime), 10.0, accuracy: 0.001)
    }

    func test_loadingBundleWithMicFile_setsMicAudioURL() throws {
        let bundleURL = try BundleFixtureBuilder.minimalValid(in: tmpDir)

        // Patch metadata to claim mic_file_present + create a tiny mic.m4a
        let metaURL = BundleLayout.metadata(in: bundleURL)
        var json = try JSONSerialization.jsonObject(with: try Data(contentsOf: metaURL)) as! [String: Any]
        var audio = json["audio"] as! [String: Any]
        audio["mic_file_present"] = true
        json["audio"] = audio
        try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted]).write(to: metaURL)
        try Data(repeating: 0x42, count: 256).write(to: BundleLayout.micAudio(in: bundleURL))

        let (recording, _) = try BundleReader.load(bundleURL)
        XCTAssertEqual(recording.micAudioURL, BundleLayout.micAudio(in: bundleURL))
    }

    func test_missingMetadata_throwsBundleInvalid() throws {
        let bundleURL = try BundleFixtureBuilder.missingMetadata(in: tmpDir)
        XCTAssertThrowsError(try BundleReader.load(bundleURL)) { error in
            guard case BundleReader.LoadError.missingMetadata = error else {
                return XCTFail("expected missingMetadata, got \(error)")
            }
        }
    }

    func test_zeroByteRecordingMov_throwsBundleInvalid() throws {
        let bundleURL = try BundleFixtureBuilder.emptyMov(in: tmpDir)
        XCTAssertThrowsError(try BundleReader.load(bundleURL)) { error in
            guard case BundleReader.LoadError.unreadableVideo = error else {
                return XCTFail("expected unreadableVideo, got \(error)")
            }
        }
    }

    func test_unsupportedSchemaVersion_throwsBundleInvalid() throws {
        let bundleURL = try BundleFixtureBuilder.tooNewSchema(in: tmpDir)
        XCTAssertThrowsError(try BundleReader.load(bundleURL)) { error in
            guard case BundleReader.LoadError.unsupportedSchemaVersion(let v) = error else {
                return XCTFail("expected unsupportedSchemaVersion, got \(error)")
            }
            XCTAssertEqual(v, 99)
        }
    }

    func test_corruptCursorJsonl_skipsBadLinesAndLoads() throws {
        let bundleURL = try BundleFixtureBuilder.corruptCursor(in: tmpDir)
        let (recording, _) = try BundleReader.load(bundleURL)
        XCTAssertEqual(recording.cursorEvents.count, 0)
    }
}
