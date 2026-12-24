import GoatolaCalendar
import GoatolaStore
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

        Settings {
            CalendarSettings(connection: delegate.calendar)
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
        SettingsLink { Text("Settings") }
        Divider()
        Button("Quit Goatola") { NSApp.terminate(nil) }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Made at launch, so a press on Record that opens the app is not lost.
    let calendar: CalendarConnection

    override init() {
        let signIn = GoogleSignIn(secrets: KeychainKeyStore())
        calendar = CalendarConnection(signIn: signIn, reader: GoogleCalendarReader(signIn: signIn))
        super.init()
    }

    // Closing the window must never stop a recording, so the app stays in the menu bar.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
