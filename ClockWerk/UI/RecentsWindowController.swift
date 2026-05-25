import AppKit
import SwiftUI

@MainActor
final class RecentsWindowController {
    private var window: NSWindow?

    func show(store: RecentItemsStore) {
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 480, height: 360),
                styleMask: [.titled, .closable, .resizable],
                backing: .buffered,
                defer: false
            )
            w.title = "Recent Recordings"
            w.center()
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: RecentRecordingsView(store: store))
            window = w
        }
        window?.makeKeyAndOrderFront(nil)
    }
}
