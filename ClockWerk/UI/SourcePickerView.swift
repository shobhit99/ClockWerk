import SwiftUI
@preconcurrency import ScreenCaptureKit
@preconcurrency import AVFoundation

@MainActor
final class SourcePickerViewModel: ObservableObject {
    @Published var displays: [SCDisplay] = []
    @Published var windows: [SCWindow] = []
    @Published var micDevices: [AVCaptureDevice] = []

    @Published var selectedDisplay: SCDisplay?
    @Published var selectedWindow: SCWindow?
    @Published var selectedMicUID: String?
    @Published var captureSystemAudio: Bool = true
    @Published var captureCursor: Bool = true
    @Published var sourceKind: SourceKind = .display

    enum SourceKind: String, CaseIterable, Identifiable {
        case display, window
        var id: Self { self }
        var label: String { self == .display ? "Display" : "Window" }
    }

    func refresh() async {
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
        let session = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone], mediaType: .audio, position: .unspecified)
        micDevices = session.devices
        if selectedMicUID == nil { selectedMicUID = micDevices.first?.uniqueID }
    }

    func buildConfig(outputDirectory: URL) -> RecordingConfig? {
        let source: RecordingConfig.Source
        switch sourceKind {
        case .display:
            guard let d = selectedDisplay else { return nil }
            source = .display(id: d.displayID, name: "Display \(d.displayID)")
        case .window:
            guard let w = selectedWindow else { return nil }
            source = .window(id: w.windowID, ownerName: w.owningApplication?.applicationName ?? "?", title: w.title ?? "?")
        }
        return RecordingConfig(
            source: source,
            micDeviceUID: selectedMicUID,
            captureSystemAudio: captureSystemAudio,
            captureCursor: captureCursor,
            countdownSeconds: 3,
            outputDirectory: outputDirectory
        )
    }
}

struct SourcePickerView: View {
    @StateObject var viewModel = SourcePickerViewModel()
    var onStart: (RecordingConfig) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker("Source", selection: $viewModel.sourceKind) {
                ForEach(SourcePickerViewModel.SourceKind.allCases) { kind in
                    Text(kind.label).tag(kind)
                }
            }
            .pickerStyle(.segmented)

            switch viewModel.sourceKind {
            case .display:
                Picker("Display", selection: $viewModel.selectedDisplay) {
                    ForEach(viewModel.displays, id: \.displayID) { d in
                        Text("Display \(d.displayID) — \(d.width)×\(d.height)").tag(Optional<SCDisplay>(d))
                    }
                }
            case .window:
                Picker("Window", selection: $viewModel.selectedWindow) {
                    ForEach(viewModel.windows, id: \.windowID) { w in
                        Text("\(w.owningApplication?.applicationName ?? "?") — \(w.title ?? "?")").tag(Optional<SCWindow>(w))
                    }
                }
            }

            Divider()

            Picker("Microphone", selection: $viewModel.selectedMicUID) {
                Text("None").tag(Optional<String>(nil))
                ForEach(viewModel.micDevices, id: \.uniqueID) { d in
                    Text(d.localizedName).tag(Optional(d.uniqueID))
                }
            }
            Toggle("Capture system audio", isOn: $viewModel.captureSystemAudio)
            Toggle("Capture cursor metadata", isOn: $viewModel.captureCursor)

            HStack {
                Spacer()
                Button("Start Recording") {
                    if let cfg = viewModel.buildConfig(outputDirectory: RecordingConfig.defaultOutputDirectory()) {
                        onStart(cfg)
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return)
                .disabled(viewModel.displays.isEmpty && viewModel.windows.isEmpty)
            }
        }
        .padding(20)
        .frame(minWidth: 480)
        .task { await viewModel.refresh() }
    }
}
