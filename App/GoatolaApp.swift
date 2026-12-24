import SwiftUI

@main
struct GoatolaApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Goatola", id: "main") {
            Color(nsColor: .windowBackgroundColor)
                .frame(minWidth: 900, minHeight: 600)
        }

        MenuBarExtra("Goatola", systemImage: "hurricane") {
            MenuBarMenu()
        }
    }
}

private struct MenuBarMenu: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open Goatola") {
            openWindow(id: "main")
            NSApp.activate()
        }
        Divider()
        Button("Quit Goatola") { NSApp.terminate(nil) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    // Closing the window must never stop a recording, so the app stays in the menu bar.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
