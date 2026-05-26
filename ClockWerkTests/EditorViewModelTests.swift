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

extension EditorViewModelTests {

    func test_mutate_recordsUndo_andProjectChange() throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        let (recording, project) = try BundleReader.load(bundle)
        let vm = try EditorViewModel(recording: recording, project: project, debounceSeconds: 10)
        let undoManager = UndoManager()
        vm.attachUndoManager(undoManager)

        let originalPadding = vm.project.padding
        vm.mutate("Change Padding") { project in
            project.padding = 0.15
        }
        XCTAssertEqual(vm.project.padding, 0.15, accuracy: 0.0001)
        XCTAssertTrue(undoManager.canUndo)

        undoManager.undo()
        XCTAssertEqual(vm.project.padding, originalPadding, accuracy: 0.0001)
        XCTAssertTrue(undoManager.canRedo)

        undoManager.redo()
        XCTAssertEqual(vm.project.padding, 0.15, accuracy: 0.0001)
    }

    func test_groupedMutation_createsSingleUndoEntry() throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        let (recording, project) = try BundleReader.load(bundle)
        let vm = try EditorViewModel(recording: recording, project: project, debounceSeconds: 10)
        let undoManager = UndoManager()
        vm.attachUndoManager(undoManager)

        let originalPadding = vm.project.padding
        vm.beginMutation("Drag Padding")
        vm.change { $0.padding = 0.10 }
        vm.change { $0.padding = 0.12 }
        vm.change { $0.padding = 0.15 }
        vm.endMutation()

        XCTAssertEqual(vm.project.padding, 0.15, accuracy: 0.0001)
        undoManager.undo()
        XCTAssertEqual(vm.project.padding, originalPadding, accuracy: 0.0001)
        XCTAssertFalse(undoManager.canUndo, "should be only one undo entry total")
    }
}

extension EditorViewModelTests {

    func test_init_runsZoomDetector_whenFlagFalse_andRecordingHasClicks() throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        let (recording, project) = try BundleReader.load(bundle)
        let clickCount = recording.cursorEvents.filter { event -> Bool in
            if case .click(_, _, _, _, let phase) = event { return phase == .down }
            return false
        }.count
        XCTAssertEqual(clickCount, 1, "fixture should have exactly 1 click-down event")

        var p = project
        p.zoomBlocks = []
        p.zoomAutoDetectionRun = false
        let vm = try EditorViewModel(recording: recording, project: p, debounceSeconds: 10)
        XCTAssertEqual(vm.project.zoomBlocks.count, 1)
        XCTAssertTrue(vm.project.zoomAutoDetectionRun)
    }

    func test_init_doesNotRunZoomDetector_whenFlagTrue() throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        var (recording, project) = try BundleReader.load(bundle)
        project.zoomAutoDetectionRun = true

        let vm = try EditorViewModel(recording: recording, project: project, debounceSeconds: 10)
        XCTAssertEqual(vm.project.zoomBlocks.count, 0, "detector should NOT have run")
        XCTAssertTrue(vm.project.zoomAutoDetectionRun)
    }

    func test_deleteZoomBlock_removesAndClearsSelection() throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        let (recording, project) = try BundleReader.load(bundle)
        let vm = try EditorViewModel(recording: recording, project: project, debounceSeconds: 10)
        vm.attachUndoManager(UndoManager())

        let block = ZoomBlock(
            id: UUID(),
            startTime: CMTime(seconds: 1, preferredTimescale: 600),
            endTime: CMTime(seconds: 3, preferredTimescale: 600),
            easeInDuration: CMTime(seconds: 0.4, preferredTimescale: 600),
            easeOutDuration: CMTime(seconds: 0.6, preferredTimescale: 600),
            zoomLevel: 2.0,
            focusKeyframes: [FocusKeyframe(time: CMTime(seconds: 1, preferredTimescale: 600), point: CGPoint(x: 0.5, y: 0.5))],
            source: .manual
        )
        vm.project.zoomBlocks = [block]
        vm.selectedZoomBlockID = block.id

        vm.deleteZoomBlock(block.id)

        XCTAssertTrue(vm.project.zoomBlocks.isEmpty)
        XCTAssertNil(vm.selectedZoomBlockID)
    }

    func test_deleteZoomBlock_undoRestoresBlockButNotSelection() throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        let (recording, project) = try BundleReader.load(bundle)
        let vm = try EditorViewModel(recording: recording, project: project, debounceSeconds: 10)
        let undoManager = UndoManager()
        vm.attachUndoManager(undoManager)

        let block = ZoomBlock(
            id: UUID(),
            startTime: CMTime(seconds: 1, preferredTimescale: 600),
            endTime: CMTime(seconds: 3, preferredTimescale: 600),
            easeInDuration: CMTime(seconds: 0.4, preferredTimescale: 600),
            easeOutDuration: CMTime(seconds: 0.6, preferredTimescale: 600),
            zoomLevel: 2.5,
            focusKeyframes: [FocusKeyframe(time: CMTime(seconds: 1, preferredTimescale: 600), point: CGPoint(x: 0.5, y: 0.5))],
            source: .manual
        )
        vm.project.zoomBlocks = [block]

        vm.deleteZoomBlock(block.id)
        XCTAssertTrue(vm.project.zoomBlocks.isEmpty)

        undoManager.undo()
        XCTAssertEqual(vm.project.zoomBlocks.count, 1)
        XCTAssertEqual(vm.project.zoomBlocks[0].id, block.id)
        XCTAssertEqual(vm.project.zoomBlocks[0].zoomLevel, 2.5, accuracy: 0.0001)
        XCTAssertNil(vm.selectedZoomBlockID, "Selection is UI state outside the mutate snapshot — undo restores project data only, not selection.")
    }

    func test_updateZoomBlock_replacesByIDAndRegistersUndo() throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        let (recording, project) = try BundleReader.load(bundle)
        let vm = try EditorViewModel(recording: recording, project: project, debounceSeconds: 10)
        let undoManager = UndoManager()
        vm.attachUndoManager(undoManager)

        let id = UUID()
        let block = ZoomBlock(
            id: id,
            startTime: CMTime(seconds: 1, preferredTimescale: 600),
            endTime: CMTime(seconds: 3, preferredTimescale: 600),
            easeInDuration: CMTime(seconds: 0.4, preferredTimescale: 600),
            easeOutDuration: CMTime(seconds: 0.6, preferredTimescale: 600),
            zoomLevel: 2.0,
            focusKeyframes: [FocusKeyframe(time: CMTime(seconds: 1, preferredTimescale: 600), point: CGPoint(x: 0.5, y: 0.5))],
            source: .manual
        )
        vm.project.zoomBlocks = [block]

        var updated = block
        updated.zoomLevel = 3.5
        vm.updateZoomBlock(updated)

        XCTAssertEqual(vm.project.zoomBlocks[0].zoomLevel, 3.5, accuracy: 0.0001)

        undoManager.undo()
        XCTAssertEqual(vm.project.zoomBlocks[0].zoomLevel, 2.0, accuracy: 0.0001)
    }

    func test_updateZoomBlock_unknownID_isNoOp() throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        let (recording, project) = try BundleReader.load(bundle)
        let vm = try EditorViewModel(recording: recording, project: project, debounceSeconds: 10)
        vm.attachUndoManager(UndoManager())

        let ghost = ZoomBlock(
            id: UUID(),
            startTime: CMTime(seconds: 1, preferredTimescale: 600),
            endTime: CMTime(seconds: 3, preferredTimescale: 600),
            easeInDuration: CMTime(seconds: 0.4, preferredTimescale: 600),
            easeOutDuration: CMTime(seconds: 0.6, preferredTimescale: 600),
            zoomLevel: 2.0,
            focusKeyframes: [FocusKeyframe(time: CMTime(seconds: 1, preferredTimescale: 600), point: CGPoint(x: 0.5, y: 0.5))],
            source: .manual
        )

        let before = vm.project.zoomBlocks
        vm.updateZoomBlock(ghost)
        XCTAssertEqual(vm.project.zoomBlocks, before, "updating an unknown block ID must not mutate the project")
    }

    func test_deleteZoomBlock_unselectedID_leavesSelectionAlone() throws {
        let bundle = try BundleFixtureBuilder.minimalValid(in: tmpDir)
        let (recording, project) = try BundleReader.load(bundle)
        let vm = try EditorViewModel(recording: recording, project: project, debounceSeconds: 10)
        vm.attachUndoManager(UndoManager())

        let mkBlock = { (start: Double, end: Double) -> ZoomBlock in
            ZoomBlock(
                id: UUID(),
                startTime: CMTime(seconds: start, preferredTimescale: 600),
                endTime: CMTime(seconds: end, preferredTimescale: 600),
                easeInDuration: CMTime(seconds: 0.4, preferredTimescale: 600),
                easeOutDuration: CMTime(seconds: 0.6, preferredTimescale: 600),
                zoomLevel: 2.0,
                focusKeyframes: [FocusKeyframe(time: CMTime(seconds: start, preferredTimescale: 600), point: CGPoint(x: 0.5, y: 0.5))],
                source: .manual
            )
        }
        let a = mkBlock(1, 3)
        let b = mkBlock(5, 7)
        vm.project.zoomBlocks = [a, b]
        vm.selectedZoomBlockID = a.id

        vm.deleteZoomBlock(b.id) // delete the *other* block

        XCTAssertEqual(vm.project.zoomBlocks.count, 1)
        XCTAssertEqual(vm.project.zoomBlocks[0].id, a.id)
        XCTAssertEqual(vm.selectedZoomBlockID, a.id, "deleting an unrelated block must not change the current selection")
    }
}
