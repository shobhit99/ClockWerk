import AppKit
import os

extension Logger {
    static let app = Logger(subsystem: "com.shobhit.clockwerk", category: "app")
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        Logger.app.info("ClockWerk launched, version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?", privacy: .public)")
    }
}
