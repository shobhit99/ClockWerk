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
                mutationName: "Change Mic Volume",
                enabled: viewModel.recording.micAudioURL != nil
            )

            audioRow(
                label: "System",
                muted: systemMutedBinding,
                volume: systemVolumeBinding,
                mutationName: "Change System Volume",
                enabled: viewModel.recording.systemAudioURL != nil
            )
        }
    }

    @ViewBuilder
    private func audioRow(label: String, muted: Binding<Bool>, volume: Binding<Double>, mutationName: String, enabled: Bool) -> some View {
        HStack {
            Button(action: { muted.wrappedValue.toggle() }) {
                Image(systemName: muted.wrappedValue ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .imageScale(.medium)
            }
            .buttonStyle(.borderless)
            .disabled(!enabled)

            Text(label).font(.callout).frame(width: 60, alignment: .leading)
            Slider(value: volume, in: 0...1.5,
                   onEditingChanged: { editing in
                if editing { viewModel.beginMutation(mutationName) }
                else { viewModel.endMutation() }
            })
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
                set: { newValue in viewModel.mutate("Toggle Mic Mute") { $0.audio.micMuted = newValue } })
    }
    private var micVolumeBinding: Binding<Double> {
        Binding(get: { viewModel.project.audio.micVolume },
                set: { newValue in viewModel.change { $0.audio.micVolume = newValue } })
    }
    private var systemMutedBinding: Binding<Bool> {
        Binding(get: { viewModel.project.audio.systemMuted },
                set: { newValue in viewModel.mutate("Toggle System Audio Mute") { $0.audio.systemMuted = newValue } })
    }
    private var systemVolumeBinding: Binding<Double> {
        Binding(get: { viewModel.project.audio.systemVolume },
                set: { newValue in viewModel.change { $0.audio.systemVolume = newValue } })
    }
}
