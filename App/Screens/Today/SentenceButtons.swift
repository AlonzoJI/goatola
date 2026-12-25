import GoatolaKit
import GoatolaLook
import SwiftUI

/// The two buttons that go with the sentence. Goatola records only when one of them is pressed.
struct SentenceButtons: View {
    enum Place { case page, popover }

    let action: TodaySentence.Action
    var place = Place.page
    @Environment(AppModel.self) private var app

    private var main: LookButtonStyle {
        place == .page ? .look(.main) : .look(.mainOnMarigold, fillsWidth: true)
    }
    private var quiet: LookButtonStyle {
        place == .page ? .look(.quiet) : .look(.quietOnMarigold, fillsWidth: true)
    }

    var body: some View {
        switch place {
        case .page:
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { buttons }
                VStack(alignment: .leading, spacing: 8) { buttons }
            }
        case .popover: VStack(spacing: 8) { buttons }
        }
    }

    @ViewBuilder private var buttons: some View {
        switch action {
        case .showRecording:
            Button("Show notes") { show(.live) }.buttonStyle(main)
            Button("Stop recording") { Task { await app.stopRecording() } }
                .buttonStyle(quiet).disabled(app.recording?.isStopping == true)
        case .openCutOff(let meeting):
            Button("Open it") {
                app.dismissCutOff()
                show(.note(meetingID: meeting.id))
            }
            .buttonStyle(main)
            Button("Not now") { app.dismissCutOff() }.buttonStyle(quiet)
        case .record(let event):
            Button("Record now") { record(event) }
                .buttonStyle(main).disabled(app.isStarting)
                .accessibilityHint("Records \(event.title)")
            recordMenu("Record something else")
        case .recordAnything:
            Button("Record a new meeting") { record() }.buttonStyle(main).disabled(app.isStarting)
            Button("Record only the mic") { record(sources: [.mic]) }.buttonStyle(quiet).disabled(app.isStarting)
                .help("For lectures and talks in the room")
        case .fixCalendar(let name):
            Button(name) { show(.calendarSetup) }.buttonStyle(main)
            recordMenu("Record a meeting")
        }
    }

    private func recordMenu(_ name: String) -> some View {
        Menu(name) {
            Button("The call and your mic") { record() }
            Button("Only the mic") { record(sources: [.mic]) }
        }
        .menuStyle(.button).menuIndicator(.hidden).buttonStyle(quiet)
        .disabled(app.isStarting)
    }

    private func record(_ event: CalendarEvent? = nil, sources: Set<AudioSource> = [.mic, .system]) {
        Task {
            await app.record(event, sources: sources)
            // The popover closes, and the notes are typed in the window.
            if place == .popover, app.recording != nil { app.openMainWindow() }
        }
    }

    private func show(_ page: Page) {
        app.page = page
        if place == .popover { app.openMainWindow() }
    }
}
