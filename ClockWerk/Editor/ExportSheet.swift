import SwiftUI
import AppKit
import UniformTypeIdentifiers

@MainActor
struct ExportSheet: View {
    @ObservedObject var viewModel: EditorViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var resolution: ExportResolution = .hd1080
    @State private var codec: ExportCodec = .h264
    @State private var bitrateMbps: Double = 10
    @State private var pickedURL: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Export").font(.title2).bold()

            switch viewModel.exportPhase {
            case .idle:
                idleView
            case .inProgress(let p):
                inProgressView(progress: p)
            case .done(let url):
                doneView(url: url)
            case .failed(let msg):
                failedView(message: msg)
            }
        }
        .padding(24)
        .frame(width: 460)
    }

    private var idleView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Resolution", selection: $resolution) {
                ForEach(ExportResolution.allCases, id: \.self) { r in
                    Text(r.displayName).tag(r)
                }
            }
            Picker("Codec", selection: $codec) {
                ForEach(ExportCodec.allCases, id: \.self) { c in
                    Text(c.displayName).tag(c)
                }
            }
            HStack {
                Text("Bitrate")
                Slider(value: $bitrateMbps, in: 2...40, step: 1)
                Text("\(Int(bitrateMbps)) Mbps")
                    .font(.system(.caption, design: .monospaced))
                    .frame(width: 80, alignment: .trailing)
            }

            HStack {
                Button("Choose location…") { pickOutputURL() }
                Spacer()
                Text(pickedURL?.lastPathComponent ?? "No file selected")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Export") {
                    guard let url = pickedURL else { return }
                    let settings = ExportSettings(
                        outputURL: url,
                        resolution: resolution.size,
                        bitrate: Int(bitrateMbps * 1_000_000),
                        fps: 60,
                        codec: codec,
                        includeAudio: true
                    )
                    viewModel.startExport(settings: settings)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(pickedURL == nil)
            }
        }
    }

    private func inProgressView(progress: Double) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ProgressView(value: progress)
            Text("\(Int(progress * 100))%")
                .font(.system(.body, design: .monospaced))
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { viewModel.cancelExport() }
            }
        }
    }

    private func doneView(url: URL) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Export complete: \(url.lastPathComponent)")
            HStack {
                Spacer()
                Button("Reveal in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
                Button("Open") {
                    NSWorkspace.shared.open(url)
                }
                Button("Done") {
                    viewModel.exportPhase = .idle
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func failedView(message: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Export failed").font(.headline)
            Text(message).font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("OK") {
                    viewModel.exportPhase = .idle
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func pickOutputURL() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = viewModel.recording.bundleURL
            .deletingPathExtension().lastPathComponent + ".mp4"
        if panel.runModal() == .OK {
            pickedURL = panel.url
        }
    }
}
