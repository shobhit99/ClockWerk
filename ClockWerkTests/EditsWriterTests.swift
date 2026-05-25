import XCTest
import CoreMedia
@testable import ClockWerk

final class EditsWriterTests: XCTestCase {

    var tmpDir: URL!

    override func setUpWithError() throws {
        tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("EditsWriterTests-\(UUID())")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tmpDir)
    }

    func test_writingAndReadingProject_roundTrips() throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        var project = Project(trim: .zeroToOneSecond)
        project.padding = 0.15
        project.background = .color(r: 0.1, g: 0.2, b: 0.3, a: 1)

        try EditsWriter.save(project, to: bundle)

        // Re-read via BundleReader and confirm Project matches
        let (_, decoded) = try BundleReader.load(bundle)
        XCTAssertEqual(decoded, project)
    }

    func test_writeIsAtomic() throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        let project = Project(trim: .zeroToOneSecond)
        try EditsWriter.save(project, to: bundle)

        let editsURL = bundle.appendingPathComponent("edits.json")
        let originalData = try Data(contentsOf: editsURL)

        var updated = project
        updated.padding = 0.2
        try EditsWriter.save(updated, to: bundle)

        let finalData = try Data(contentsOf: editsURL)
        XCTAssertNotEqual(finalData, originalData)

        let decoded = try Project.decoder.decode(Project.self, from: finalData)
        XCTAssertEqual(decoded.padding, 0.2, accuracy: 0.0001)
    }
}
