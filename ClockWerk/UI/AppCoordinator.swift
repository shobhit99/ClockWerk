import SwiftUI
import AppKit
@preconcurrency import ScreenCaptureKit
import AVFoundation
import CoreMedia
import os

@MainActor
final class AppCoordinator: ObservableObject {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "coordinator")

    enum Phase: Equatable {
        case picking
        case countingDown
        case recording(startedAt: Date)
        case finalizing
    }

    @Published var phase: Phase = .picking
    @Published var elapsed: TimeInterval = 0
    @Published var lastError: String?

    let permissions = PermissionsCoordinator()
    let recents = RecentItemsStore()
    private let session = RecordingSession()
    private let countdown = CountdownOverlayController()
    private let panel = RecorderPanelController()
    private let hotkeys = HotkeyManager()

    private var screenSource: ScreenCaptureSource?
    private var micSource: MicCaptureSource?
    private var cursorSource: CursorCaptureSource?
    private var consumerTasks: [Task<Void, Never>] = []
    private var elapsedTimer: Timer?
    private var startDate: Date?
    private var pendingWriter: BundleWriter?
    private var pendingBundleURL: URL?
    private var openEditors: [EditorWindowController] = []

    lazy var toolbar = RecordingToolbarController(coordinator: self)
    let recentsWindow = RecentsWindowController()

    init() { }

    func start(config: RecordingConfig) async {
        guard phase == .picking else { return }
        do {
            let target = try await resolveScreenTarget(config: config)
            let screen = ScreenCaptureSource(target: target, captureSystemAudio: config.captureSystemAudio)
            let mic = MicCaptureSource(deviceUID: config.micDeviceUID)
            let cursor = CursorCaptureSource(tap: CGEventTapMouseEventTap())
            self.screenSource = screen
            self.micSource = mic
            self.cursorSource = cursor

            let bundleURL = BundleLayout.newBundleURL(in: config.outputDirectory)
            let movie = AVAssetWriterMovieWriter(outputURL: BundleLayout.movie(in: bundleURL))

            let sourceInfo: Metadata.SourceInfo
            let videoWidth: Int
            let videoHeight: Int
            switch target {
            case .display(let d):
                videoWidth = d.width
                videoHeight = d.height
            case .window(let w):
                let scale = NSScreen.main?.backingScaleFactor ?? 2
                videoWidth = max(Int(w.frame.width * scale), 64)
                videoHeight = max(Int(w.frame.height * scale), 64)
            }
            switch config.source {
            case .display(let id, let name):
                sourceInfo = .display(displayId: UInt32(id), displayName: name)
            case .window(let id, let owner, let title):
                sourceInfo = .window(windowId: UInt32(id), ownerName: owner, title: title)
            }
            let writer = BundleWriter(
                bundleURL: bundleURL,
                movieWriter: movie,
                sourceInfo: sourceInfo,
                video: .init(width: videoWidth, height: videoHeight, fps: 60, codec: "h264", colorSpace: "sRGB"),
                audio: .init(micDeviceUID: config.micDeviceUID ?? "", sampleRateHz: 48_000, channelCount: 1)
            )

            try await writer.start()
            try await session.prepare(screen: screen, mic: mic, cursor: cursor)

            phase = .countingDown
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                countdown.show(seconds: config.countdownSeconds) {
                    cont.resume()
                }
            }

            try await session.start()
            await writer.startSession(at: CMClockGetTime(CMClockGetHostTimeClock()))
            startConsumers(screen: screen, mic: mic, cursor: cursor, writer: writer)

            startDate = Date()
            phase = .recording(startedAt: startDate!)
            try? hotkeys.register(HotkeyManager.defaultStopHotkey) { [weak self] in
                Task { @MainActor in await self?.stopRequested() }
            }
            panel.show(onStop: { [weak self] in Task { await self?.stopRequested() } })
            elapsedTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self, let start = self.startDate else { return }
                    self.elapsed = Date().timeIntervalSince(start)
                    self.panel.updateElapsed(self.elapsed)
                }
            }

            self.pendingWriter = writer
            self.pendingBundleURL = bundleURL
        } catch {
            Self.logger.error("start failed: \(String(describing: error), privacy: .public)")
            lastError = String(describing: error)
            phase = .picking
        }
    }

    private func startConsumers(
        screen: ScreenCaptureSource,
        mic: MicCaptureSource,
        cursor: CursorCaptureSource,
        writer: BundleWriter
    ) {
        let videoSamples = screen.videoSamples
        let audioSamples = screen.systemAudioSamples
        // cursor.events is nonisolated, so we can reference it directly
        let cursorEvents = cursor.events
        consumerTasks.append(Task.detached {
            for await frame in videoSamples { _ = await writer.append(video: frame) }
        })
        consumerTasks.append(Task.detached {
            for await buf in audioSamples { _ = await writer.append(systemAudio: buf) }
        })
        // mic.samples is an actor-isolated property; capture it with await before entering the loop
        consumerTasks.append(Task.detached {
            let micSamples = await mic.samples
            for await buf in micSamples { _ = await writer.append(mic: buf) }
        })
        consumerTasks.append(Task.detached {
            for await ev in cursorEvents { _ = await writer.append(cursor: ev) }
        })
    }

    func stopRequested() async {
        guard case .recording = phase else { return }
        phase = .finalizing
        hotkeys.unregisterAll()
        elapsedTimer?.invalidate(); elapsedTimer = nil
        panel.hide()

        await session.stop()
        for t in consumerTasks { t.cancel() }
        consumerTasks.removeAll()

        guard let writer = pendingWriter, let bundleURL = pendingBundleURL else {
            phase = .picking
            return
        }
        do {
            let durationMs = Int(elapsed * 1000)
            _ = try await writer.finalize(durationMs: durationMs)
            recents.add(bundleURL)
            do {
                let (recording, project) = try BundleReader.load(bundleURL)
                let editor = try EditorWindowController(recording: recording, project: project)
                editor.onClose = { [weak self, weak editor] in
                    guard let self = self, let editor = editor else { return }
                    self.openEditors.removeAll { $0 === editor }
                }
                editor.show()
                openEditors.append(editor)
            } catch {
                Self.logger.error("could not open editor for new bundle: \(String(describing: error), privacy: .public)")
                lastError = "Couldn't open editor: \(error.localizedDescription)"
            }
        } catch {
            Self.logger.error("finalize failed: \(String(describing: error), privacy: .public)")
            lastError = String(describing: error)
        }
        pendingWriter = nil
        pendingBundleURL = nil
        startDate = nil
        elapsed = 0
        phase = .picking
    }

    // MARK: - Open existing recording

    /// Show an open panel filtered to .clockwerk bundles, then open the chosen
    /// one in the editor (same path as post-recording open).
    func showOpenRecordingPanel() {
        let panel = NSOpenPanel()
        panel.title = "Open Recording"
        panel.message = "Choose a .clockwerk recording to open in the editor."
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        // .clockwerk is a directory bundle; treat it as a single item so the user
        // selects the bundle rather than entering it. allowedFileTypes is the
        // simplest filter (no Info.plist UTType registration required for v1).
        panel.treatsFilePackagesAsDirectories = false
        panel.allowedFileTypes = ["clockwerk"]
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                self?.openBundle(at: url)
            }
        }
    }

    /// Read a .clockwerk bundle and open it in a fresh editor window. Mirrors the
    /// post-recording flow in `stopRequested()` so undo/save/preview all work.
    func openBundle(at url: URL) {
        do {
            let (recording, project) = try BundleReader.load(url)
            let editor = try EditorWindowController(recording: recording, project: project)
            editor.onClose = { [weak self, weak editor] in
                guard let self = self, let editor = editor else { return }
                self.openEditors.removeAll { $0 === editor }
            }
            editor.show()
            openEditors.append(editor)
            recents.add(url)
        } catch {
            Self.logger.error("openBundle failed: \(String(describing: error), privacy: .public)")
            lastError = "Couldn't open \(url.lastPathComponent): \(error.localizedDescription)"
        }
    }

    private func resolveScreenTarget(config: RecordingConfig) async throws -> ScreenCaptureSource.Target {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        switch config.source {
        case .display(let id, _):
            guard let d = content.displays.first(where: { $0.displayID == id }) else {
                throw CaptureError.deviceUnavailable("display \(id) not found")
            }
            return .display(d)
        case .window(let id, _, _):
            guard let w = content.windows.first(where: { $0.windowID == id }) else {
                throw CaptureError.windowDisappeared
            }
            return .window(w)
        }
    }
}
