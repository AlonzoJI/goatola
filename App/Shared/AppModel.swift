import AppKit
import Foundation
import GoatolaKit
import GoatolaStore
import Observation

/// Where the main window is.
enum Page: Hashable {
    case setup, today, library, calendarSetup, live, templates
    case note(meetingID: String)
    case ask(meetingID: String)
}

/// The state every screen shares. Screens read it from the environment and never keep their own copy.
@MainActor @Observable
final class AppModel {
    var page: Page
    /// One line about something that just went wrong, shown on every page.
    var notice: String?
    private(set) var recording: Recording?
    private(set) var isStarting = false
    /// Meetings that were recording when Goatola last closed.
    private(set) var cutOff: [Meeting] = []

    let services: Services
    let settings: AppSettings
    let calendar: CalendarWatch
    let connection: CalendarConnection
    let finisher: Finisher

    /// Set by the menu bar item, which is there even when every window is closed.
    @ObservationIgnored var openMainWindow: () -> Void = {}

    private let editor: MeetingEditor
    private var launch: Task<Void, Never>?
    private var listeners: [Task<Void, Never>] = []

    init(services: Services, settings: AppSettings) {
        self.services = services
        self.settings = settings
        editor = MeetingEditor(store: services.store)
        calendar = CalendarWatch(services: services, settings: settings)
        finisher = Finisher(services: services, editor: editor, settings: settings)
        page = settings.hasFinishedSetup ? .today : .setup
        connection = CalendarConnection(signIn: services.signIn, reader: services.calendar)
        connection.onChange = { [calendar] in calendar.restart() }
    }

    // MARK: Launch

    /// Call once. Recording waits for the first part, so a new meeting is never taken for one that was cut off.
    func start() {
        guard launch == nil else { return }
        let unfinished = Task { await findUnfinished() }
        launch = Task { _ = await unfinished.value }
        calendar.restart()
        listeners = [
            Task {
                for meeting in await unfinished.value {
                    // After a crash Jared may want to add to the note first, so only a stopped meeting is written.
                    await finisher.transcribe(meeting.id, thenWrite: meeting.status == .transcribing)
                }
            },
            Task { for await eventID in services.calendar.recordTaps() { await record(eventID: eventID) } },
            Task {
                for await _ in NotificationCenter.default.notifications(named: .NSCalendarDayChanged).map({ _ in () }) {
                    calendar.restart()
                }
            },
            Task { [store = services.store] in
                await (store as? SQLiteMeetingStore)?.cleanUpDaily { 7 }
            },
        ]
    }

    /// For tests.
    func launched() async { await launch?.value }

    private func findUnfinished() async -> [Meeting] {
        do {
            cutOff = try await services.store.markInterrupted()
            var unfinished: [Meeting] = []
            for meeting in try await services.store.meetings(MeetingFilter(limit: 100)).map(\.meeting) {
                switch meeting.status {
                case .interrupted, .transcribing: unfinished.append(meeting)
                case .writing: try await editor.change(meeting.id) { $0.status = .noteFailed }
                case .recording, .transcribed, .finished, .noteFailed: break
                }
            }
            return unfinished
        } catch {
            notice = "Goatola could not read its library. Quit it and open it again."
            return []
        }
    }

    func dismissCutOff() { cutOff = [] }

    // MARK: Recording

    /// Only call this when Jared presses Record.
    func record(_ event: CalendarEvent? = nil, sources: Set<AudioSource> = [.mic, .system]) async {
        if let recording {
            page = .live
            if event == nil || event?.id != recording.meeting.calendarEventID {
                notice = "Goatola is still recording \(recording.meeting.title). Stop it before you start another."
            }
            return
        }
        guard !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        notice = nil
        await launch?.value
        do {
            recording = try await Recording.start(event, sources: sources, services: services, editor: editor)
            page = .live
        } catch {
            notice =
                switch error {
                case RecorderFailure.code(.micDenied):
                    "Goatola can’t use the mic. Turn it on for Goatola in System Settings, then record again."
                case RecorderFailure.code(.diskFull):
                    "This Mac is out of space, so nothing was recorded. Free some space and try again."
                default: "The recording did not start. Try again."
                }
        }
    }

    /// Starts at once and fills in the event when the calendar has it.
    private func record(eventID: String) async {
        openMainWindow()
        if let event = calendar.events.first(where: { $0.id == eventID }) { return await record(event) }
        guard recording == nil else { return await record() }
        await record()
        guard let started = recording, let event = await calendar.find(eventID), !started.isStopping else { return }
        await started.attach(event)
    }

    /// Returns once the audio is safe. The transcript and note are finished after that.
    func stopRecording() async {
        guard let stopped = recording, !stopped.isStopping else { return }
        await stopped.stop()
        recording = nil
        if page == .live { page = .note(meetingID: stopped.id) }
        Task { await finisher.finish(stopped) }
    }
}
