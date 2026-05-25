import SwiftUI

@main
struct ClockWerkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()  // no main window; toolbar is the UI
        }
    }
}
