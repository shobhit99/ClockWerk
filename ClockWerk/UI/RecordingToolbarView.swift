import SwiftUI
import AppKit
@preconcurrency import ScreenCaptureKit
@preconcurrency import AVFoundation

// MARK: - ToolbarViewModel

@MainActor
final class ToolbarViewModel: ObservableObject {
    enum SourceMode: String { case display, window, area, device }

    enum SystemAudioMode { case allApps, selectedApps, off }

    @Published var sourceMode: SourceMode = .display
    @Published var displays: [SCDisplay] = []
    @Published var windows: [SCWindow] = []
    @Published var micDevices: [AVCaptureDevice] = []
    @Published var selectedDisplay: SCDisplay?
    @Published var selectedWindow: SCWindow?
    @Published var selectedMicUID: String?  // nil means "No microphone"
    @Published var systemAudioMode: SystemAudioMode = .allApps
    @Published var isRefreshing = false

    func refresh() async {
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            displays = content.displays
            windows = content.windows.filter { ($0.title?.isEmpty == false) && $0.frame.width > 100 }
            if selectedDisplay == nil { selectedDisplay = displays.first }
            if selectedWindow == nil { selectedWindow = windows.first }
        } catch {
            displays = []
            windows = []
        }
        let session = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone],
            mediaType: .audio,
            position: .unspecified
        )
        micDevices = session.devices
        if selectedMicUID == nil { selectedMicUID = micDevices.first?.uniqueID }
    }

    func buildConfig(outputDirectory: URL) -> RecordingConfig? {
        let source: RecordingConfig.Source
        switch sourceMode {
        case .display:
            guard let d = selectedDisplay else { return nil }
            source = .display(id: d.displayID, name: "Display \(d.displayID)")
        case .window:
            guard let w = selectedWindow else { return nil }
            source = .window(
                id: w.windowID,
                ownerName: w.owningApplication?.applicationName ?? "?",
                title: w.title ?? "?"
            )
        case .area, .device:
            return nil
        }
        let captureSystemAudio = systemAudioMode != .off
        return RecordingConfig(
            source: source,
            micDeviceUID: selectedMicUID,
            captureSystemAudio: captureSystemAudio,
            captureCursor: true,
            countdownSeconds: 3,
            outputDirectory: outputDirectory
        )
    }
}

// MARK: - RecordingToolbarView

struct RecordingToolbarView: View {
    @ObservedObject var viewModel: ToolbarViewModel
    @ObservedObject var coordinator: AppCoordinator

    var body: some View {
        HStack(spacing: 0) {
            // X close
            ToolbarCloseButton {
                NSApp.terminate(nil)
            }

            divider

            // Source mode group
            HStack(spacing: 2) {
                displayButton
                windowButton
                ToolbarButton(
                    icon: "square.dashed",
                    label: "Area",
                    enabled: false,
                    help: "Coming in Phase 1.5",
                    action: {}
                )
                ToolbarButton(
                    icon: "iphone",
                    label: "Device",
                    enabled: false,
                    help: "iOS capture coming in Phase 10",
                    action: {}
                )
            }

            divider

            // Camera (disabled, icon-only)
            ToolbarButton(
                icon: "video.slash",
                label: "",
                enabled: false,
                help: "No camera (webcam in Phase 6)",
                action: {}
            )

            divider

            // Microphone picker
            microphoneMenu

            divider

            // System audio menu
            systemAudioMenu

            divider

            // Gear menu
            gearMenu

            divider

            // Record / Stop button
            recordButton
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(.regularMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5)
        )
    }

    // MARK: - Divider

    private var divider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.1))
            .frame(width: 1, height: 32)
            .padding(.horizontal, 6)
    }

    // MARK: - Display Button

    private var displayButton: some View {
        VStack(spacing: 3) {
            Menu {
                if viewModel.displays.isEmpty {
                    Text("No displays found")
                } else {
                    ForEach(viewModel.displays, id: \.displayID) { d in
                        Button("Display \(d.displayID) — \(d.width)×\(d.height)") {
                            viewModel.selectedDisplay = d
                            viewModel.sourceMode = .display
                        }
                    }
                }
            } label: {
                Image(systemName: "display")
                    .font(.system(size: 15))
                    .imageScale(.large)
                    .foregroundStyle(viewModel.sourceMode == .display ? Color.accentColor : Color.primary)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()

            Text("Display")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }

    // MARK: - Window Button

    private var windowButton: some View {
        VStack(spacing: 3) {
            Menu {
                if viewModel.windows.isEmpty {
                    Text("No windows found")
                } else {
                    ForEach(viewModel.windows, id: \.windowID) { w in
                        Button("\(w.owningApplication?.applicationName ?? "?") — \(w.title ?? "?")") {
                            viewModel.selectedWindow = w
                            viewModel.sourceMode = .window
                        }
                    }
                }
            } label: {
                Image(systemName: "macwindow")
                    .font(.system(size: 15))
                    .imageScale(.large)
                    .foregroundStyle(viewModel.sourceMode == .window ? Color.accentColor : Color.primary)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()

            Text("Window")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }

    // MARK: - Microphone Menu

    private var microphoneMenu: some View {
        let selectedName: String = {
            guard let uid = viewModel.selectedMicUID,
                  let dev = viewModel.micDevices.first(where: { $0.uniqueID == uid })
            else { return "No microphone" }
            let name = dev.localizedName
            return name.count > 18 ? String(name.prefix(17)) + "…" : name
        }()
        let icon = viewModel.selectedMicUID == nil ? "mic.slash" : "mic"

        return VStack(spacing: 3) {
            Menu {
                Button("No microphone") {
                    viewModel.selectedMicUID = nil
                }
                if !viewModel.micDevices.isEmpty {
                    Divider()
                    ForEach(viewModel.micDevices, id: \.uniqueID) { d in
                        Button(d.localizedName) {
                            viewModel.selectedMicUID = d.uniqueID
                        }
                    }
                }
            } label: {
                Image(systemName: icon)
                    .font(.system(size: 15))
                    .imageScale(.large)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()

            Text(selectedName)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }

    // MARK: - System Audio Menu

    private var systemAudioMenu: some View {
        let icon = viewModel.systemAudioMode == .off ? "speaker.slash" : "speaker.wave.2"
        let label: String = {
            switch viewModel.systemAudioMode {
            case .allApps: return "System audio"
            case .selectedApps: return "System: selected"
            case .off: return "No system audio"
            }
        }()

        return VStack(spacing: 3) {
            Menu {
                Button {
                    viewModel.systemAudioMode = .allApps
                } label: {
                    HStack {
                        if viewModel.systemAudioMode == .allApps {
                            Image(systemName: "checkmark")
                        }
                        Text("Record system audio from all apps")
                    }
                }
                Button {
                    // Phase 7 — disabled
                } label: {
                    Text("Record system audio from selected apps")
                }
                .disabled(true)
                .help("Phase 7")
                Button {
                    viewModel.systemAudioMode = .off
                } label: {
                    HStack {
                        if viewModel.systemAudioMode == .off {
                            Image(systemName: "checkmark")
                        }
                        Text("Don't record system audio")
                    }
                }
            } label: {
                HStack(spacing: 2) {
                    Image(systemName: icon)
                        .font(.system(size: 15))
                        .imageScale(.large)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .medium))
                        .imageScale(.small)
                        .offset(y: 1)
                }
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()

            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }

    // MARK: - Gear Menu

    private var gearMenu: some View {
        Menu {
            Button("Show Recent Recordings…") {
                coordinator.recentsWindow.show(store: coordinator.recents)
            }
            Divider()
            Button("Open Screen Recording Permissions") {
                coordinator.permissions.openSettings(for: .screenRecording)
            }
            Button("Open Microphone Permissions") {
                coordinator.permissions.openSettings(for: .microphone)
            }
            Button("Open Accessibility Permissions") {
                coordinator.permissions.openSettings(for: .accessibility)
            }
            Divider()
            Button("About ClockWerk") {
                NSApp.orderFrontStandardAboutPanel(nil)
            }
            Button("Quit") {
                NSApp.terminate(nil)
            }
        } label: {
            toolbarMenuLabel(icon: "gearshape", label: "", isSelected: false, showsCaret: true)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    // MARK: - Record Button

    private var recordButton: some View {
        let isRecording: Bool = {
            if case .recording = coordinator.phase { return true }
            if case .finalizing = coordinator.phase { return true }
            return false
        }()

        return RecordStopButton(isRecording: isRecording) {
            if isRecording {
                Task { await coordinator.stopRequested() }
            } else {
                guard let config = viewModel.buildConfig(
                    outputDirectory: RecordingConfig.defaultOutputDirectory()
                ) else { return }
                Task { await coordinator.start(config: config) }
            }
        }
    }

    // MARK: - Helper

    @ViewBuilder
    private func toolbarMenuLabel(
        icon: String,
        label: String,
        isSelected: Bool,
        showsCaret: Bool = false
    ) -> some View {
        VStack(spacing: 3) {
            HStack(spacing: 2) {
                Image(systemName: icon)
                    .font(.system(size: 15))
                    .imageScale(.large)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                if showsCaret {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .medium))
                        .imageScale(.small)
                        .offset(y: 1)
                }
            }
            if !label.isEmpty {
                Text(label)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }
}
