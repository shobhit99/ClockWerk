import SwiftUI

struct RecorderPanelContentView: View {
    var elapsedSeconds: TimeInterval = 0
    let onStop: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(Color.red)
                .frame(width: 10, height: 10)
                .opacity(blinkOpacity)
            Text(formatted(elapsedSeconds))
                .font(.system(.body, design: .monospaced))
            Spacer()
            Button("Stop", action: onStop)
                .keyboardShortcut(".", modifiers: [.command, .option])
                .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(width: 220, height: 36)
    }

    private var blinkOpacity: Double {
        Int(elapsedSeconds.rounded(.down)) % 2 == 0 ? 1.0 : 0.4
    }

    private func formatted(_ s: TimeInterval) -> String {
        let total = Int(s)
        let h = total / 3600
        let m = (total % 3600) / 60
        let sec = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, sec) }
        return String(format: "%02d:%02d", m, sec)
    }
}
