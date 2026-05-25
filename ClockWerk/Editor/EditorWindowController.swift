import AppKit
import SwiftUI
import os

@MainActor
final class EditorWindowController {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "editor")

    private var window: NSWindow?
    private var windowDelegate: WindowDelegate?
    private let recording: Recording
    private let project: Project
    private let resources: RenderResources
    private let compositor: Compositor
    private let playback: PlaybackController
    private let frameSource: VideoFrameSource

    /// Callback fired when the window is closed; AppCoordinator uses this to drop its reference.
    var onClose: (() -> Void)?

    init(recording: Recording, project: Project) throws {
        self.recording = recording
        self.project = project
        let resources = try RenderResources()
        self.resources = resources
        self.compositor = Compositor(resources: resources)
        self.playback = PlaybackController(
            clock: RealPlaybackClock(),
            trim: project.trim,
            duration: recording.duration
        )
        self.frameSource = VideoFrameSource(assetURL: recording.videoURL)
    }

    func show() {
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1280, height: 720),
                styleMask: [.titled, .closable, .resizable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            w.title = recording.bundleURL.deletingPathExtension().lastPathComponent
            w.center()
            w.isReleasedWhenClosed = false
            let view = EditorView(
                recording: recording,
                project: project,
                resources: resources,
                compositor: compositor,
                playback: playback,
                frameSource: frameSource
            )
            w.contentView = NSHostingView(rootView: view)
            let delegate = WindowDelegate { [weak self] in
                self?.window = nil
                self?.windowDelegate = nil
                self?.onClose?()
            }
            w.delegate = delegate
            windowDelegate = delegate
            window = w
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private final class WindowDelegate: NSObject, NSWindowDelegate {
        let onClose: () -> Void
        init(onClose: @escaping () -> Void) { self.onClose = onClose }
        func windowWillClose(_ notification: Notification) { onClose() }
    }
}
