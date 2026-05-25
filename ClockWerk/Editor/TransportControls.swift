import SwiftUI
import CoreMedia

@MainActor
struct TransportControls: View {
    @ObservedObject var playback: PlaybackController

    var body: some View {
        HStack(spacing: 16) {
            Spacer()
            Button(action: { playback.seek(to: playback.trim.inTime) }) {
                Image(systemName: "backward.end.fill").imageScale(.medium)
            }
            .buttonStyle(.borderless)
            .help("Jump to start")

            Button(action: { playback.togglePlay() }) {
                Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                    .imageScale(.large)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.borderless)
            .keyboardShortcut(.space, modifiers: [])
            .help(playback.isPlaying ? "Pause" : "Play")

            Button(action: { playback.seek(to: playback.trim.outTime) }) {
                Image(systemName: "forward.end.fill").imageScale(.medium)
            }
            .buttonStyle(.borderless)
            .help("Jump to end")

            Text(timeLabel)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(minWidth: 90, alignment: .center)
            Spacer()
        }
    }

    private var timeLabel: String {
        // currentTime is absolute (within the full recording), but we display it
        // relative to the trim's in-point so it reads naturally against the trim's
        // total duration. Clamped to [0, duration] for safety.
        let rawCur = CMTimeGetSeconds(playback.currentTime) - CMTimeGetSeconds(playback.trim.inTime)
        let total = CMTimeGetSeconds(playback.trim.duration)
        let cur = max(0, min(rawCur, total))
        return "\(format(cur)) / \(format(total))"
    }

    private func format(_ s: Double) -> String {
        guard s.isFinite, s >= 0 else { return "00:00" }
        let total = Int(s.rounded(.down))
        let m = total / 60
        let sec = total % 60
        return String(format: "%02d:%02d", m, sec)
    }
}
