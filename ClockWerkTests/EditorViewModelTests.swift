import XCTest
import CoreMedia
@testable import ClockWerk

@MainActor
final class EditorViewModelTests: XCTestCase {

    var tmpDir: URL!

    override func setUpWithError() throws {
        tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("EditorViewModelTests-\(UUID())")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tmpDir)
    }

    func test_saveImmediately_writesEditsJson() async throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        let (recording, project) = try BundleReader.load(bundle)
        let vm = try EditorViewModel(recording: recording, project: project, debounceSeconds: 1.0)

        vm.project.padding = 0.15
        vm.saveImmediately()

        let editsURL = bundle.appendingPathComponent("edits.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: editsURL.path), "edits.json must be written after saveImmediately()")
        let decoded = try Project.decoder.decode(Project.self, from: try Data(contentsOf: editsURL))
        XCTAssertEqual(decoded.padding, 0.15, accuracy: 0.0001)
    }

    func test_mutatingProject_schedulesDebouncedSave() async throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        let (recording, project) = try BundleReader.load(bundle)
        let vm = try EditorViewModel(recording: recording, project: project, debounceSeconds: 0.15)

        vm.project.padding = 0.10
        XCTAssertFalse(FileManager.default.fileExists(atPath: bundle.appendingPathComponent("edits.json").path),
                       "save should not have fired yet")

        try await Task.sleep(nanoseconds: 350_000_000)

        XCTAssertTrue(FileManager.default.fileExists(atPath: bundle.appendingPathComponent("edits.json").path),
                      "save should have fired by now")
    }

    func test_multipleMutations_coalesceIntoOneSave() async throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        let (recording, project) = try BundleReader.load(bundle)
        let vm = try EditorViewModel(recording: recording, project: project, debounceSeconds: 0.2)

        vm.project.padding = 0.05
        try await Task.sleep(nanoseconds: 50_000_000)
        vm.project.padding = 0.10
        try await Task.sleep(nanoseconds: 50_000_000)
        vm.project.padding = 0.15

        XCTAssertFalse(FileManager.default.fileExists(atPath: bundle.appendingPathComponent("edits.json").path))

        try await Task.sleep(nanoseconds: 400_000_000)

        let editsURL = bundle.appendingPathComponent("edits.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: editsURL.path))
        let decoded = try Project.decoder.decode(Project.self, from: try Data(contentsOf: editsURL))
        XCTAssertEqual(decoded.padding, 0.15, accuracy: 0.0001, "only the latest value should be persisted")
    }
}
