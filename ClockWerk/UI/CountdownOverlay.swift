import SwiftUI
import AppKit

@MainActor
final class CountdownOverlayController {
    private var window: NSWindow?

    /// Show a click-through full-screen overlay counting down `seconds` to 1, then call `onComplete`.
    func show(seconds: Int, onComplete: @escaping () -> Void) {
        guard window == nil else { return }
        let screenFrame = NSScreen.main?.frame ?? .zero
        let w = NSWindow(contentRect: screenFrame, styleMask: .borderless, backing: .buffered, defer: false)
        w.level = .screenSaver
        w.backgroundColor = .clear
        w.isOpaque = false
        w.ignoresMouseEvents = true
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        w.sharingType = .none // do not capture self
        let view = CountdownView(seconds: seconds) { [weak self] in
            self?.dismiss()
            onComplete()
        }
        w.contentView = NSHostingView(rootView: view)
        w.makeKeyAndOrderFront(nil)
        window = w
    }

    func dismiss() {
        window?.orderOut(nil)
        window = nil
    }
}

private struct CountdownView: View {
    let seconds: Int
    let onComplete: () -> Void
    @State private var current: Int

    init(seconds: Int, onComplete: @escaping () -> Void) {
        self.seconds = seconds
        self.onComplete = onComplete
        _current = State(initialValue: seconds)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            Text("\(current)")
                .font(.system(size: 240, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .shadow(radius: 16)
                .id(current)
                .transition(.scale.combined(with: .opacity))
        }
        .task {
            while current > 1 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                withAnimation(.easeInOut(duration: 0.2)) { current -= 1 }
            }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            onComplete()
        }
    }
}
