import SwiftUI

@main
struct ClockWerkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()  // no main window; toolbar is the UI
        }
        .commands {
            // Adding any command in the .newItem group causes SwiftUI to insert
            // a File menu between the app menu and Edit. We replace the default
            // "New …" group entirely with our "Open Recording…" item.
            CommandGroup(replacing: .newItem) {
                Button("Open Recording…") {
                    appDelegate.coordinator.showOpenRecordingPanel()
                }
                .keyboardShortcut("o", modifiers: .command)
            }
        }
    }
}
