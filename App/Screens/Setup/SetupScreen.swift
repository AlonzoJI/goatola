import GoatolaKit
import GoatolaLook
import SwiftUI

/// First run. Each step is done only when its test has passed.
struct SetupScreen: View {
    private enum Step: Hashable { case mic, system, model }
    private enum Result: Equatable { case working, passed, failed(String) }

    @Environment(AppModel.self) private var app
    @State private var results: [Step: Result] = [:]
    @State private var downloaded = 0.0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                TwoToneHeadline("Set up Goatola.", detail: "Each step checks that it really works.")
                step(
                    .mic, "Your mic", "Goatola records your side. Say something while it listens.", button: "Test the mic",
                    passed: "Goatola can hear your mic.", privacyPane: "Privacy_Microphone", run: testMic)
                step(
                    .system, "The other side", "Goatola plays a sound and checks that it can hear it.",
                    button: "Test the sound", passed: "Goatola can hear what this Mac plays.",
                    privacyPane: "Privacy_ScreenCapture", run: testSystemAudio)
                step(
                    .model, "Speech model", "It writes the transcript on this Mac. The download is about 700 MB.",
                    button: "Get the speech model", passed: "The speech model is ready.", privacyPane: nil, run: getModel)
                calendarStep
                Button("Done") {
                    app.settings.hasFinishedSetup = true
                    app.page = .today
                }
                .buttonStyle(.look(.main, size: .regular))
            }
            .padding(56)
            .frame(maxWidth: 760, alignment: .leading)
        }
        .task { await app.connection.refresh() }
    }

    private func step(
        _ step: Step, _ name: String, _ detail: String, button: String, passed: String, privacyPane: String?,
        run: @escaping () async -> Result
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name).textStyle(.label)
            Text(detail).textStyle(.body).foregroundStyle(.look(.gray))
            switch results[step] {
            case .passed: Text(passed).textStyle(.body)
            case .failed(let reason): Text(reason).textStyle(.body)
            case .working where step == .model: ProgressView(value: downloaded).frame(width: 240).accessibilityLabel(name)
            case .working, nil: EmptyView()
            }
            HStack(spacing: 8) {
                Button(button) {
                    Task {
                        results[step] = .working
                        results[step] = await run()
                    }
                }
                .disabled(results.values.contains(.working) || app.recording != nil)
                if case .failed = results[step], let privacyPane,
                    let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(privacyPane)")
                {
                    Link("Open System Settings", destination: url)
                }
            }
            .buttonStyle(.look(.quiet, size: .regular))
        }
    }

    private var calendarStep: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Google Calendar").textStyle(.label)
            Text(calendarStatus).textStyle(.body).foregroundStyle(.look(.gray))
            Button("Set up Google Calendar") { app.page = .calendarSetup }.buttonStyle(.look(.quiet, size: .regular))
        }
    }

    private var calendarStatus: String {
        if let problem = app.connection.problem { return problem }
        guard app.connection.access == .allowed else { return "Shows your next meeting and reminds you to record." }
        let count = app.calendar.watched.count
        if count == 0 { return "Connected. Choose at least one calendar to watch." }
        return count == 1 ? "Connected. Watching 1 calendar." : "Connected. Watching \(count) calendars."
    }

    private func testMic() async -> Result {
        do {
            return try await app.services.recorder.testMic()
                ? .passed : .failed("Goatola heard nothing. Check that the mic is not muted and that the right one is chosen.")
        } catch RecorderFailure.code(.micDenied) {
            return .failed("macOS did not let Goatola use the mic. Turn it on for Goatola in System Settings.")
        } catch { return .failed("The mic could not be opened. Check that it is connected and try again.") }
    }

    private func testSystemAudio() async -> Result {
        let silent = "Goatola did not hear the sound. Turn on system audio recording for Goatola in System Settings and try again."
        return (try? await app.services.recorder.testSystemAudio()) == true ? .passed : .failed(silent)
    }

    private func getModel() async -> Result {
        do {
            for try await progress in app.services.recorder.prepareSpeechModel() { downloaded = progress }
            return .passed
        } catch { return .failed(error.localizedDescription) }
    }
}
