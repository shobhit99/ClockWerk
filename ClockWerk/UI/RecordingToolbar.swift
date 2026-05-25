import AppKit
import SwiftUI

@MainActor
final class RecordingToolbarController {
    private var panel: NSPanel?
    let viewModel: ToolbarViewModel
    private let coordinator: AppCoordinator

    init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        self.viewModel = ToolbarViewModel()
    }

    func show() {
        if panel == nil {
            let p = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 720, height: 56),
                styleMask: [.nonactivatingPanel, .borderless, .resizable],
                backing: .buffered,
                defer: false
            )
            p.isFloatingPanel = true
            p.level = .statusBar
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            p.sharingType = .none
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = true
            p.becomesKeyOnlyIfNeeded = true
            p.isMovableByWindowBackground = true

            let toolbarView = RecordingToolbarView(viewModel: viewModel, coordinator: coordinator)
            let host = NSHostingView(rootView: toolbarView)
            host.translatesAutoresizingMaskIntoConstraints = false
            p.contentView = host

            // Position near top-center of main screen
            if let screen = NSScreen.main {
                let f = screen.visibleFrame
                let fitting = host.fittingSize
                let w = max(fitting.width, 640)
                let h = fitting.height > 0 ? fitting.height : 72
                let x = f.midX - w / 2
                let y = f.maxY - 80
                p.setFrame(NSRect(x: x, y: y, width: w, height: h), display: true)
            }
            p.orderFront(nil)
            panel = p
        }
        Task { await viewModel.refresh() }
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
    }
}
