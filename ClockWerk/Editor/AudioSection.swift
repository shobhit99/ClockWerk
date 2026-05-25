import SwiftUI

@MainActor
struct AudioSection: View {
    @ObservedObject var viewModel: EditorViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Audio").font(.headline)

            audioRow(
                label: "Mic",
                muted: micMutedBinding,
                volume: micVolumeBinding,
                enabled: viewModel.recording.micAudioURL != nil
            )

            audioRow(
                label: "System",
                muted: systemMutedBinding,
                volume: systemVolumeBinding,
                enabled: viewModel.recording.systemAudioURL != nil
            )
        }
    }

    @ViewBuilder
    private func audioRow(label: String, muted: Binding<Bool>, volume: Binding<Double>, enabled: Bool) -> some View {
        HStack {
            Button(action: { muted.wrappedValue.toggle() }) {
                Image(systemName: muted.wrappedValue ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .imageScale(.medium)
            }
            .buttonStyle(.borderless)
            .disabled(!enabled)

            Text(label).font(.callout).frame(width: 60, alignment: .leading)
            Slider(value: volume, in: 0...1.5)
                .disabled(!enabled || muted.wrappedValue)
            Text(String(format: "%.0f%%", volume.wrappedValue * 100))
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)
        }
        .opacity(enabled ? 1 : 0.4)
    }

    private var micMutedBinding: Binding<Bool> {
        Binding(get: { viewModel.project.audio.micMuted },
                set: { viewModel.project.audio.micMuted = $0 })
    }
    private var micVolumeBinding: Binding<Double> {
        Binding(get: { viewModel.project.audio.micVolume },
                set: { viewModel.project.audio.micVolume = $0 })
    }
    private var systemMutedBinding: Binding<Bool> {
        Binding(get: { viewModel.project.audio.systemMuted },
                set: { viewModel.project.audio.systemMuted = $0 })
    }
    private var systemVolumeBinding: Binding<Double> {
        Binding(get: { viewModel.project.audio.systemVolume },
                set: { viewModel.project.audio.systemVolume = $0 })
    }
}
