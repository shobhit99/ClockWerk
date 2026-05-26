import Foundation
import Combine
import CoreMedia
import os

@MainActor
final class EditorViewModel: ObservableObject {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "editorViewModel")

    let recording: Recording
    @Published var project: Project {
        didSet { scheduleSave() }
    }

    // MARK: - Undo / Redo

    private(set) var undoManager: UndoManager?

    // MARK: - Selection

    /// ID of the currently-selected zoom block in the timeline. `nil` when no block
    /// is selected (the inspector then shows the all-blocks list view). Editor UI
    /// state only — not persisted to edits.json.
    @Published var selectedZoomBlockID: UUID?

    /// The zoom block currently selected by `selectedZoomBlockID`, or `nil` if no
    /// selection or the ID no longer exists (e.g., after an undo that removed it).
    var selectedZoomBlock: ZoomBlock? {
        guard let id = selectedZoomBlockID else { return nil }
        return project.zoomBlocks.first { $0.id == id }
    }

    private var pendingMutationSnapshot: (name: String, project: Project)?

    func attachUndoManager(_ manager: UndoManager?) {
        self.undoManager = manager
    }

    /// Atomic mutation: snapshots current state, applies the change, records undo.
    func mutate(_ actionName: String, _ change: (inout Project) -> Void) {
        let snapshot = project
        change(&project)
        undoManager?.registerUndo(withTarget: self) { [self] vm in
            vm.mutate(actionName) { $0 = snapshot }
        }
        undoManager?.setActionName(actionName)
    }

    /// Begin a grouped mutation (typically for slider drags or timeline-handle drags).
    /// Snapshots current state. Subsequent `change` calls modify project without recording undo.
    /// `endMutation` records a single undo entry restoring to the snapshot.
    func beginMutation(_ actionName: String) {
        pendingMutationSnapshot = (actionName, project)
    }

    /// Modify project during a grouped mutation. No-op if no mutation is in progress.
    func change(_ block: (inout Project) -> Void) {
        block(&project)
    }

    func endMutation() {
        guard let pending = pendingMutationSnapshot else { return }
        pendingMutationSnapshot = nil
        undoManager?.registerUndo(withTarget: self) { [self] vm in
            vm.mutate(pending.name) { $0 = pending.project }
        }
        undoManager?.setActionName(pending.name)
    }

    // MARK: - Zoom block mutations

    /// Delete a zoom block by ID. Registered as one undo entry ("Delete Zoom").
    /// If the deleted block was selected, the selection is also cleared (and restored
    /// by undo — selectedZoomBlock will resolve again once the block is back).
    func deleteZoomBlock(_ id: UUID) {
        mutate("Delete Zoom") { project in
            project.zoomBlocks.removeAll { $0.id == id }
        }
        if selectedZoomBlockID == id {
            selectedZoomBlockID = nil
        }
    }

    /// Replace a zoom block (matched by ID) with the given updated value. Atomic
    /// undo entry. If no block with that ID exists, this is a no-op (no mutation,
    /// no undo entry). Use `beginMutation`/`change`/`endMutation` for slider/drag
    /// gestures instead — this is for one-shot updates (toggles, picker changes).
    func updateZoomBlock(_ block: ZoomBlock, actionName: String = "Edit Zoom") {
        guard project.zoomBlocks.contains(where: { $0.id == block.id }) else { return }
        mutate(actionName) { project in
            if let idx = project.zoomBlocks.firstIndex(where: { $0.id == block.id }) {
                project.zoomBlocks[idx] = block
            }
        }
    }

    /// Wipe all auto-detected zoom blocks and re-run the detector against the
    /// recording's cursor events. Manual blocks are preserved. Useful after the
    /// auto-detection algorithm changes (e.g., during dev) and for users who
    /// want to start over without losing their hand-crafted blocks. Atomic
    /// undo entry ("Regenerate Auto-Zooms"). Selection is cleared because the
    /// previously-selected block may no longer exist.
    func regenerateAutoZoomBlocks() {
        let detected = ZoomDetector.detect(
            events: recording.cursorEvents,
            recordingDuration: recording.duration,
            videoSize: CGSize(
                width: recording.metadata.video.width,
                height: recording.metadata.video.height
            )
        )
        mutate("Regenerate Auto-Zooms") { project in
            project.zoomBlocks.removeAll { $0.source == .auto }
            project.zoomBlocks.append(contentsOf: detected)
            project.zoomBlocks.sort { $0.startTime < $1.startTime }
        }
        selectedZoomBlockID = nil
    }

    /// Create a manual zoom block at the playhead. Defaults: 2.0× zoom, single
    /// focus keyframe at video centre, 0.6s ease-in/out, ~1.5s total span
    /// (0.2s pre-lead, 1.3s post-hold), clamped to [0, recording.duration].
    /// Registered as one undo entry ("Add Zoom") and auto-selected so the
    /// inspector flips straight to the per-block controls.
    func addZoomBlock(atPlayhead time: CMTime) {
        let timescale: CMTimeScale = 600
        let preLead = CMTime(seconds: 0.2, preferredTimescale: timescale)
        let postHold = CMTime(seconds: 1.3, preferredTimescale: timescale)
        let easeIn = CMTime(seconds: 0.6, preferredTimescale: timescale)
        let easeOut = CMTime(seconds: 0.6, preferredTimescale: timescale)

        let rawStart = CMTimeSubtract(time, preLead)
        let rawEnd = CMTimeAdd(time, postHold)
        let startTime = CMTimeMaximum(.zero, rawStart)
        let endTime = CMTimeMinimum(recording.duration, rawEnd)

        let block = ZoomBlock(
            id: UUID(),
            startTime: startTime,
            endTime: endTime,
            easeInDuration: easeIn,
            easeOutDuration: easeOut,
            zoomLevel: 2.0,
            focusKeyframes: [
                FocusKeyframe(time: startTime, point: CGPoint(x: 0.5, y: 0.5))
            ],
            source: .manual
        )

        mutate("Add Zoom") { project in
            project.zoomBlocks.append(block)
        }
        selectedZoomBlockID = block.id
    }

    let playback: PlaybackController
    let compositor: Compositor
    let resources: RenderResources
    let frameSource: VideoFrameSource

    private let debounceSeconds: TimeInterval
    private var saveTask: Task<Void, Never>?

    // MARK: - Export

    enum ExportPhase: Equatable {
        case idle
        case inProgress(Double)
        case done(URL)
        case failed(String)
    }

    @Published var exportPhase: ExportPhase = .idle
    private var exportTask: Task<Void, Never>?

    func startExport(settings: ExportSettings) {
        guard exportTask == nil else { return }
        exportPhase = .inProgress(0)
        let project = self.project
        let recording = self.recording
        let resources = self.resources
        let compositor = self.compositor
        exportTask = Task { @MainActor [weak self] in
            guard let self = self else { return }
            do {
                let url = try await ExportPipeline.export(
                    project: project,
                    recording: recording,
                    settings: settings,
                    resources: resources,
                    compositor: compositor,
                    progress: { @MainActor [weak self] p in
                        self?.exportPhase = .inProgress(p)
                    }
                )
                self.exportPhase = .done(url)
                self.exportTask = nil
            } catch ExportPipeline.ExportError.cancelled {
                self.exportPhase = .idle
                self.exportTask = nil
            } catch {
                self.exportPhase = .failed(error.localizedDescription)
                self.exportTask = nil
            }
        }
    }

    func cancelExport() {
        exportTask?.cancel()
    }

    init(recording: Recording, project: Project, debounceSeconds: TimeInterval = 1.0) throws {
        self.recording = recording
        self.project = project
        self.debounceSeconds = debounceSeconds

        let res = try RenderResources()
        self.resources = res
        self.compositor = Compositor(resources: res)
        self.playback = PlaybackController(
            clock: RealPlaybackClock(),
            trim: project.trim,
            duration: recording.duration
        )
        self.frameSource = VideoFrameSource(assetURL: recording.videoURL)

        // Auto-detect zoom blocks on first open. Direct assignment, NOT via mutate() —
        // auto-detection is not a user action and shouldn't be undoable.
        if !self.project.zoomAutoDetectionRun {
            let detected = ZoomDetector.detect(
                events: recording.cursorEvents,
                recordingDuration: recording.duration,
                videoSize: CGSize(
                    width: recording.metadata.video.width,
                    height: recording.metadata.video.height
                )
            )
            self.project.zoomBlocks = detected
            self.project.zoomAutoDetectionRun = true
            // The @Published didSet triggers debounced save automatically.
        }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let interval = debounceSeconds
        let snapshot = project
        let bundleURL = recording.bundleURL
        saveTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            if Task.isCancelled { return }
            self.performSave(project: snapshot, bundleURL: bundleURL)
        }
    }

    func saveImmediately() {
        saveTask?.cancel()
        saveTask = nil
        performSave(project: project, bundleURL: recording.bundleURL)
    }

    private func performSave(project: Project, bundleURL: URL) {
        do {
            try EditsWriter.save(project, to: bundleURL)
            Self.logger.info("edits.json saved")
        } catch {
            Self.logger.error("save failed: \(String(describing: error), privacy: .public)")
        }
    }

    deinit {
        saveTask?.cancel()
        exportTask?.cancel()
    }
}
