import SwiftUI

@main
struct ClockWerkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup("ClockWerk") {
            Text("ClockWerk — Phase 1 scaffold")
                .frame(minWidth: 480, minHeight: 320)
                .padding()
        }
        .windowResizability(.contentSize)
    }
}
