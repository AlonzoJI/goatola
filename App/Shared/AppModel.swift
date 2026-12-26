import AppKit
import Foundation
import GoatolaKit
import GoatolaStore
import Observation

/// Where the main window is.
enum Page: Hashable {
    case setup, today, library, calendarSetup, live, templates
    case note(meetingID: String)
    /// Rough notes beside a video's transcript.
    case video(meetingID: String)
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
    let videoOpener = VideoOpener()

    /// Set by the menu bar item, which is there even when every window is closed.
    @ObservationIgnored var openMainWindow: () -> Void = {}

    private let editor: MeetingEditor
    private var drafts: [String: NoteDraft] = [:]
    private var roughDrafts: [String: RoughDraft] = [:]
    private var stopping: Task<Void, Never>?
    private var stoppedToQuit: Recording?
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
            Task {
                // After a failed read the next try can be minutes away, so opening Goatola tries at once.
                for await _ in NotificationCenter.default.notifications(named: NSApplication.didBecomeActiveNotification)
                    .map({ _ in () }) where calendar.problem != nil
                {
                    calendar.restart()
                }
            },
            Task { [store = services.store, settings] in
                await (store as? SQLiteMeetingStore)?.cleanUpDaily { await settings.keepDays }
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
                case is RecorderFailure: "The recording did not start. Try again."
                default: "The recording did not start. Check that this Mac has free space, then try again."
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
        guard let stopped = await endRecording() else { return }
        Task { await finisher.finish(stopped) }
    }

    /// Nil when there is nothing to stop, or when another press is already stopping it.
    private func endRecording() async -> Recording? {
        guard let stopped = recording else { return nil }
        guard !stopped.isStopping else {
            await stopping?.value
            return nil
        }
        let task = Task {
            await stopped.stop()
            stopping = nil
            recording = nil
            finisher.keep(stopped)
            if page == .live { page = .note(meetingID: stopped.id) }
        }
        stopping = task
        await task.value
        return stopped
    }

    // MARK: Quitting

    var hasUnsavedWork: Bool {
        finisher.hasUnsavedWork || drafts.values.contains(where: \.isUnsaved)
            || roughDrafts.values.contains(where: \.isUnsaved)
    }

    /// Stops a recording and saves what was typed. Returns false when something is still only in memory.
    /// The transcript and note are left for the next launch, because macOS will not wait for them.
    func prepareToQuit() async -> Bool {
        if let stopped = await endRecording() { stoppedToQuit = stopped }
        var isSaved = await finisher.saveEverything()
        for draft in drafts.values { isSaved = await draft.saveNow() && isSaved }
        for draft in roughDrafts.values { isSaved = await draft.saveNow() && isSaved }
        return isSaved
    }

    /// Picks up where `prepareToQuit` left off when Jared decides not to quit.
    func stayOpen() {
        guard let stopped = stoppedToQuit else { return }
        stoppedToQuit = nil
        Task { await finisher.finish(stopped) }
    }

    // MARK: Finished notes

    /// Edits the library has not taken yet are still here when Jared comes back to the page.
    func draft(for meetingID: String) -> NoteDraft {
        drafts = drafts.filter { $0.value.isUnsaved }
        if let draft = drafts[meetingID] { return draft }
        let draft = NoteDraft { [store = services.store] in try await store.saveEditedNote($0, for: meetingID) }
        drafts[meetingID] = draft
        return draft
    }

    /// The rough notes of a video. Call `load` on it when the page opens.
    func roughDraft(for meetingID: String) -> RoughDraft {
        roughDrafts = roughDrafts.filter { $0.value.isUnsaved || $0.key == meetingID }
        if let draft = roughDrafts[meetingID] { return draft }
        let draft = RoughDraft(id: meetingID, store: services.store)
        roughDrafts[meetingID] = draft
        return draft
    }

    /// Uses the newest version of the template. Nobody in a video plays a part, so that is never asked.
    func useTemplate(_ template: Template, forVideo meetingID: String) async {
        do {
            guard let version = try await services.store.templateVersions(template.id).first else {
                throw StoreError.notFound(template.id)
            }
            try await editor.change(meetingID) {
                $0.templateID = version.templateID
                $0.templateVersion = version.version
                $0.myPart = nil
            }
        } catch {
            notice = "The template could not be changed. Check that this Mac has free space, then try again."
        }
    }

    /// Pass nil to take the meeting out of its folder.
    func move(_ meetingID: String, to folder: Folder?) async {
        do { try await editor.change(meetingID) { $0.folderID = folder?.id } } catch {
            notice = "The folder could not be changed. Check that this Mac has free space, then try again."
        }
    }

    /// Uses the folder that already has this name when there is one.
    func move(_ meetingID: String, toFolderNamed name: String) async {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        do {
            let known = try await services.store.folders().first { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
            let folder = known ?? Folder(name: name)
            if known == nil { try await services.store.saveFolder(folder) }
            await move(meetingID, to: folder)
        } catch {
            notice = "The folder could not be made. Check that this Mac has free space, then try again."
        }
    }
}
