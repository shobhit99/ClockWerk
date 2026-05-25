import AppKit
import os
import SwiftUI

extension Logger {
    static let app = Logger(subsystem: "com.shobhit.clockwerk", category: "app")
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let coordinator = AppCoordinator()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Use .regular so the dock icon shows — easier to test/launch/quit during development.
        NSApp.setActivationPolicy(.regular)
        Logger.app.info("ClockWerk launched, version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?", privacy: .public)")

        coordinator.toolbar.show()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
