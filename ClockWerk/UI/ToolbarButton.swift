import SwiftUI

/// A reusable toolbar button: SF Symbol icon on top, label text below.
/// Supports hover highlight, pressed state, disabled state with tooltip,
/// and an optional trailing caret for menu buttons.
struct ToolbarButton: View {
    let icon: String
    let label: String
    var showsCaret: Bool = false
    var enabled: Bool = true
    var help: String? = nil
    let action: () -> Void

    @State private var isHovering = false
    @State private var isPressed = false

    var body: some View {
        Button(action: {
            guard enabled else { return }
            action()
        }) {
            VStack(spacing: 3) {
                HStack(spacing: 2) {
                    Image(systemName: icon)
                        .font(.system(size: 15))
                        .imageScale(.large)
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
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(backgroundColor)
            )
            .opacity(enabled ? 1.0 : 0.55)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .onHover { hovering in
            isHovering = hovering
        }
        .if(help != nil) { view in
            view.help(help!)
        }
    }

    private var backgroundColor: Color {
        if !enabled { return .clear }
        if isPressed { return Color.white.opacity(0.18) }
        if isHovering { return Color.white.opacity(0.12) }
        return .clear
    }
}

extension View {
    @ViewBuilder
    fileprivate func `if`(_ condition: Bool, transform: (Self) -> some View) -> some View {
        if condition {
            transform(self)
        } else {
            self
        }
    }
}

/// Close button variant — just an icon, no label.
struct ToolbarCloseButton: View {
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(isHovering ? Color.white : Color.white.opacity(0.6))
        }
        .buttonStyle(.plain)
        .onHover { hovering in isHovering = hovering }
        .padding(.horizontal, 4)
    }
}

/// The distinct red Record / Stop button.
struct RecordStopButton: View {
    let isRecording: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                ZStack {
                    Circle()
                        .fill(isHovering ? Color.red.opacity(0.85) : Color.red)
                        .frame(width: 28, height: 28)
                    if isRecording {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.white)
                            .frame(width: 12, height: 12)
                    } else {
                        Circle()
                            .fill(Color.white)
                            .frame(width: 10, height: 10)
                    }
                }
                Text(isRecording ? "Stop" : "Rec")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
        .onHover { hovering in isHovering = hovering }
    }
}
