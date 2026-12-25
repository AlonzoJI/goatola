import AVFoundation
import GoatolaLook
import SwiftUI

/// What macOS lets Goatola do, as far as macOS says.
struct PermissionSettings: View {
    @Environment(AppModel.self) private var app
    @State private var mic = AVCaptureDevice.authorizationStatus(for: .audio)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            row("Mic", micWords)
            row("Sound from other apps", "macOS does not say if this is on. Test it to find out.")
            if let problem = app.calendar.reminderProblem { row("Reminders", problem) }
            HStack(spacing: 8) {
                Button("Test the mic and sound") {
                    app.page = .setup
                    app.openMainWindow()
                }
                if let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                    Link("Open System Settings", destination: settings)
                }
            }
            .buttonStyle(.look(.quiet, size: .regular))
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            mic = AVCaptureDevice.authorizationStatus(for: .audio)
        }
    }

    private var micWords: String {
        switch mic {
        case .authorized: "Allowed"
        case .notDetermined: "macOS asks the first time you record."
        case .denied, .restricted: "Off, so Goatola can’t record your side."
        @unknown default: "Unknown"
        }
    }

    private func row(_ name: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).textStyle(.label)
            Text(detail).textStyle(.detail).foregroundStyle(.look(.gray)).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
