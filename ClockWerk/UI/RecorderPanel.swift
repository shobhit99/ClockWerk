import AppKit
import SwiftUI

@MainActor
final class RecorderPanelController {
    private var panel: NSPanel?

    func show(onStop: @escaping () -> Void) {
        guard panel == nil else { return }
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 56),
            styleMask: [.nonactivatingPanel, .titled, .closable, .utilityWindow, .hudWindow],
            backing: .buffered,
            defer: false
        )
        p.title = "ClockWerk"
        p.isFloatingPanel = true
        p.becomesKeyOnlyIfNeeded = true
        p.hidesOnDeactivate = false
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        p.sharingType = .none // exclude from screen capture
        p.contentView = NSHostingView(rootView: RecorderPanelContentView(onStop: onStop))

        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            p.setFrameTopLeftPoint(NSPoint(x: f.maxX - 240, y: f.maxY - 20))
        }
        p.orderFront(nil)
        panel = p
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
    }

    func updateElapsed(_ seconds: TimeInterval) {
        if let host = panel?.contentView as? NSHostingView<RecorderPanelContentView> {
            host.rootView.elapsedSeconds = seconds
            host.invalidateIntrinsicContentSize()
        }
    }
}
