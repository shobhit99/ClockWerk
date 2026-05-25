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

    let playback: PlaybackController
    let compositor: Compositor
    let resources: RenderResources
    let frameSource: VideoFrameSource

    private let debounceSeconds: TimeInterval
    private var saveTask: Task<Void, Never>?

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
    }
}
