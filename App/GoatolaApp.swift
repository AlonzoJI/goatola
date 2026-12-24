import GoatolaLook
import SwiftUI

@main
struct GoatolaApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Goatola", id: "main") {
            WithApp(launch: delegate.launch) { MainWindow() }
                .frame(minWidth: 900, minHeight: 600)
        }
        .defaultSize(width: 1_160, height: 780)

        MenuBarExtra {
            WithApp(launch: delegate.launch) { PopoverScreen() }
        } label: {
            MenuBarLabel(launch: delegate.launch)
        }
        .menuBarExtraStyle(.window)

        Settings {
            WithApp(launch: delegate.launch) { SettingsScreen() }
        }
    }
}

/// The library opens once, at launch, and everything depends on it.
enum Launch {
    case ready(AppModel)
    case failed(String)

    var app: AppModel? { if case .ready(let app) = self { app } else { nil } }
}

private struct WithApp<Content: View>: View {
    let launch: Launch
    @ViewBuilder let content: () -> Content

    var body: some View {
        switch launch {
        case .ready(let app): content().environment(app)
        case .failed(let reason):
            Text(reason).textStyle(.body).foregroundStyle(.look(.ink)).padding(56)
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(.look(.ground))
        }
    }
}

private struct MenuBarLabel: View {
    let launch: Launch
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let isRecording = launch.app?.recording != nil
        Image(systemName: isRecording ? "record.circle.fill" : "hurricane")
            .accessibilityLabel(isRecording ? "Goatola is recording" : "Goatola")
            .onAppear {
                launch.app?.openMainWindow = {
                    openWindow(id: "main")
                    NSApp.activate()
                }
            }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Made at launch, so a press on Record that opens the app is not lost.
    let launch: Launch

    override init() {
        GeistFonts.register()
        launch = Self.makeLaunch()
        super.init()
    }

    private static func makeLaunch() -> Launch {
        #if DEBUG
        if CommandLine.arguments.contains("--sample") {
            let defaults = UserDefaults(suiteName: "com.jaredalonzo.goatola.sample") ?? .standard
            return .ready(AppModel(services: .sample(), settings: AppSettings(defaults)))
        }
        #endif
        do {
            return .ready(AppModel(services: try .live(), settings: AppSettings(.standard)))
        } catch {
            return .failed(LiveServices.words(for: error))
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let app = launch.app else { return }
        app.start()
        showAppearance(of: app.settings)
    }

    /// Applies the choice now and again after each change.
    private func showAppearance(of settings: AppSettings) {
        NSApp.appearance = withObservationTracking {
            switch settings.appearance {
            case .system: nil
            case .light: NSAppearance(named: .aqua)
            case .dark: NSAppearance(named: .darkAqua)
            }
        } onChange: { [weak self] in
            Task { @MainActor in self?.showAppearance(of: settings) }
        }
    }

    // Closing the window must never stop a recording, so the app stays in the menu bar.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let app = launch.app, app.recording != nil else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Goatola is still recording"
        alert.informativeText = "If you quit, the recording stops and is kept. The note is written the next time you open Goatola."
        alert.addButton(withTitle: "Keep recording")
        alert.addButton(withTitle: "Stop and quit")
        NSApp.activate()
        guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        Task {
            await app.stopRecording()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
