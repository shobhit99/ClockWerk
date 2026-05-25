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
            let initialSize = NSSize(width: 760, height: 72)
            let p = NSPanel(
                contentRect: NSRect(origin: .zero, size: initialSize),
                styleMask: [.nonactivatingPanel, .borderless],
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
            host.autoresizingMask = [.width, .height]
            host.frame = NSRect(origin: .zero, size: initialSize)
            p.contentView = host

            // Force a layout pass so we can read the natural size
            host.layoutSubtreeIfNeeded()
            let natural = host.fittingSize
            let w = max(natural.width, initialSize.width)
            let h = max(natural.height, initialSize.height)

            // Position near top-center of main screen
            if let screen = NSScreen.main {
                let f = screen.visibleFrame
                let x = f.midX - w / 2
                let y = f.maxY - 24 - h
                p.setFrame(NSRect(x: x, y: y, width: w, height: h), display: true)
            } else {
                p.setContentSize(NSSize(width: w, height: h))
            }

            p.orderFrontRegardless()
            NSApp.activate(ignoringOtherApps: true)
            panel = p
        }
        Task { await viewModel.refresh() }
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
    }
}
