import SwiftUI

@main
struct ClockWerkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup("ClockWerk") {
            ContentView()
        }
    }
}
