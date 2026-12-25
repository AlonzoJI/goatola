import Foundation
import GoatolaCalendar
import GoatolaKit
import Observation
import Synchronization

/// The time in a recording, without pauses.
final class RecordingTime: Sendable {
    private struct State {
        var before = Duration.zero
        var runningSince: ContinuousClock.Instant? = .now
    }

    private let state = Mutex(State())

    var ms: Int {
        let time = state.withLock { $0.before + ($0.runningSince.map { .now - $0 } ?? .zero) }
        return Int(time / .milliseconds(1))
    }

    func halt() {
        state.withLock {
            if let since = $0.runningSince { $0.before += .now - since }
            $0.runningSince = nil
        }
    }

    func resume() { state.withLock { if $0.runningSince == nil { $0.runningSince = .now } } }
}

/// One meeting while it records, and until its last words are saved.
@MainActor @Observable
final class Recording: Identifiable {
    static let newTitle = "New meeting"
    static let defaultTemplateID = "general-meeting"

    private(set) var meeting: Meeting
    private(set) var guests: [Guest]
    private(set) var template: TemplateVersion?
    private var hasChosenTemplate = false
    private(set) var segments: [Segment] = []
    /// Words still being heard. At most one for each track.
    private(set) var drafts: [AudioSource: HeardSegment] = [:]
    private(set) var levels: [AudioSource: Double] = [:]
    /// Tracks that failed and are being tried again. The other one keeps recording.
    private(set) var lostTracks: Set<AudioSource> = []
    private(set) var problems: Set<RecorderErrorCode> = []
    private(set) var isPaused = false
    private(set) var isStopping = false
    /// Something Jared asked for did not work, in words for the screen.
    private(set) var notice: String?

    private(set) var window: WatchedWindow?
    private(set) var screens: [Screen] = []

    /// What Jared types. Saved about half a second after each change.
    var notesText = "" {
        didSet { if notesText != oldValue { saveNotesSoon() } }
    }
    private(set) var notesAreUnsaved = false

    let time = RecordingTime()
    private let sources: Set<AudioSource>
    /// Tracks whose audio could not be written. Saving a note says nothing about these.
    private var unwrittenTracks: Set<AudioSource> = []
    /// Tracks that saved again after the disk was full.
    private var savingAgain: Set<AudioSource> = []
    /// Set when words may be missing, so the transcript is written again from the audio.
    private(set) var needsTranscript = false

    nonisolated let id: String
    private let services: Services
    private let editor: MeetingEditor
    private var rawNotes = RawNotes()
    /// Changes to the meeting that the library did not take, oldest first.
    private var unsavedChanges: [@Sendable (inout Meeting) -> Void] = []
    private var unsavedGuests: [Guest]?
    private var savingNotes: Task<Void, Never>?
    private var hearing: Task<Void, Never>?
    private var watching: Task<Void, Never>?

    private init(
        _ meeting: Meeting, guests: [Guest], template: TemplateVersion?, sources: Set<AudioSource>, services: Services,
        editor: MeetingEditor
    ) {
        id = meeting.id
        self.meeting = meeting
        self.guests = guests
        self.template = template
        self.sources = sources
        self.services = services
        self.editor = editor
    }

    /// Saves the meeting first, so a crash a moment later still leaves something to come back to.
    static func start(
        _ event: CalendarEvent?, sources: Set<AudioSource>, services: Services, editor: MeetingEditor
    ) async throws -> Recording {
        let id = UUID().uuidString
        let folder = services.folder.recording(for: id)
        var choice: LastChoice?
        if let event { choice = try await services.store.lastChoice(for: event) }
        let template = try await services.store.templateVersions(choice?.templateID ?? defaultTemplateID).first
        let meeting = Meeting(
            id: id, title: event?.title ?? newTitle, startedAt: .now, folderID: choice?.folderID,
            templateID: template?.templateID, templateVersion: template?.version, myPart: template?.fixedPart,
            calendarEventID: event?.id, seriesID: event?.seriesID, status: .recording,
            audioPath: folder.path(percentEncoded: false))
        try await services.store.save(meeting, guests: event?.guests ?? [])
        do {
            let stream = try await services.recorder.start(
                RecordingRequest(meetingID: id, folder: folder, sources: sources))
            let recording = Recording(
                meeting, guests: event?.guests ?? [], template: template, sources: sources, services: services,
                editor: editor)
            recording.hearing = Task { for await event in stream { await recording.handle(event) } }
            return recording
        } catch {
            // Nothing was recorded, so an empty meeting would only be confusing.
            try? await services.store.deleteMeeting(id)
            throw error
        }
    }

    // MARK: What the recorder hears

    private func handle(_ event: RecorderEvent) async {
        switch event {
        case .level(let source, let rms):
            levels[source] = rms
            lostTracks.remove(source)
            // A track only sends its level after a write that worked.
            if unwrittenTracks.remove(source) != nil { clearSaveFailure() }
            if source == .mic { problems.remove(.micDenied) }
            if problems.contains(.diskFull) {
                savingAgain.insert(source)
                // One track can save silence on a full disk, so it takes both to say there is room again.
                if savingAgain.isSuperset(of: sources) { problems.remove(.diskFull) }
            }
            if !unsavedChanges.isEmpty { await change { _ in } }
        case .segment(let heard) where !heard.isFinal:
            drafts[heard.source] = heard.text.isEmpty ? nil : heard
        case .segment(let heard):
            drafts[heard.source] = nil
            guard !heard.text.isEmpty else { return }
            do {
                segments.append(try await services.store.append(heard, to: id))
                clearSaveFailure()
            } catch {
                needsTranscript = true
                problems.insert(.saveFailed)
            }
        case .error(.trackLost, let source):
            if let source { lostTracks.insert(source) }
        case .error(let code, let source):
            problems.insert(code)
            if code == .saveFailed { unwrittenTracks.formUnion(source.map { [$0] } ?? sources) }
            if code == .diskFull { savingAgain = [] }
            if code == .modelUnavailable { needsTranscript = true }
        }
    }

    /// Waits for the last words.
    func heardEverything() async { await hearing?.value }

    // MARK: Controls

    func pause() async {
        do {
            try await services.recorder.pause()
            time.halt()
            isPaused = true
        } catch { notice = "The recording could not be paused." }
    }

    func resume() async {
        do {
            try await services.recorder.resume()
            time.resume()
            isPaused = false
        } catch { notice = "The recording could not go on after the pause. Stop it to keep what was recorded." }
    }

    /// Returns once the audio is safe on disk. The last words can still be on their way.
    func stop() async {
        guard !isStopping else { return }
        isStopping = true
        time.halt()
        await stopWatching()
        try? await saveNotesNow()
        _ = try? await services.recorder.stop()
        let endedAt = Date.now
        await change {
            $0.status = .transcribing
            $0.endedAt = endedAt
        }
    }

    // MARK: Details

    func rename(_ title: String) async {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title != meeting.title else { return }
        await change { $0.title = title }
    }

    /// Call this only for Jared's own choice. The calendar never replaces it.
    func choose(_ template: TemplateVersion) async {
        hasChosenTemplate = true
        await use(template)
    }

    private func use(_ template: TemplateVersion) async {
        let closesAsk = self.template?.askLive == false || !template.askLive
        self.template = template
        await change {
            $0.templateID = template.templateID
            $0.templateVersion = template.version
            $0.myPart = template.fixedPart
            $0.askStaysClosed = $0.askStaysClosed || closesAsk
        }
    }

    func choose(_ part: MyPart?) async { await change { $0.myPart = part } }

    /// Fills in the event when recording began before the calendar was read.
    func attach(_ event: CalendarEvent) async {
        let choice = try? await services.store.lastChoice(for: event)
        let isNew = meeting.title == Self.newTitle
        guests = event.guests
        await change(guests: event.guests) {
            if isNew { $0.title = event.title }
            $0.calendarEventID = event.id
            $0.seriesID = event.seriesID
            $0.folderID = choice?.folderID ?? $0.folderID
        }
        if !hasChosenTemplate, let templateID = choice?.templateID, templateID != meeting.templateID,
            let template = try? await services.store.templateVersions(templateID).first
        {
            await use(template)
        }
    }

    private func change(guests: [Guest]? = nil, _ body: @escaping @Sendable (inout Meeting) -> Void) async {
        let bodies = unsavedChanges + [body]
        let guests = guests ?? unsavedGuests
        unsavedChanges = []
        unsavedGuests = nil
        do {
            meeting = try await editor.change(id, guests: guests) { meeting in for body in bodies { body(&meeting) } }
            clearSaveFailure()
        } catch {
            // The screen should still show what is true now, and the next try saves all of it.
            body(&meeting)
            unsavedChanges = bodies + unsavedChanges
            unsavedGuests = unsavedGuests ?? guests
            problems.insert(.saveFailed)
        }
    }

    private func clearSaveFailure() {
        if !notesAreUnsaved, unsavedChanges.isEmpty, unwrittenTracks.isEmpty { problems.remove(.saveFailed) }
    }

    var hasUnsavedWork: Bool { notesAreUnsaved || !unsavedChanges.isEmpty }

    /// Saves the notes, the title and anything else the library did not take before.
    func saveEverything() async throws {
        if !unsavedChanges.isEmpty { await change { _ in } }
        try await saveNotesNow()
        if !unsavedChanges.isEmpty { throw RecorderFailure.code(.saveFailed) }
    }

    // MARK: Rough notes

    private func saveNotesSoon() {
        notesAreUnsaved = true
        guard savingNotes == nil else { return }
        savingNotes = Task {
            while notesAreUnsaved {
                try? await Task.sleep(for: .milliseconds(500))
                do { try await saveNotesNow() } catch { try? await Task.sleep(for: .seconds(2)) }
            }
            savingNotes = nil
        }
    }

    /// Does nothing when everything typed is already saved.
    func saveNotesNow() async throws {
        guard notesAreUnsaved else { return }
        let text = notesText
        rawNotes = RoughNotes.lines(in: text, replacing: rawNotes)
        do {
            try await services.store.saveRawNotes(rawNotes, for: id)
            notesAreUnsaved = text != notesText
            clearSaveFailure()
        } catch {
            problems.insert(.saveFailed)
            throw error
        }
    }

    // MARK: The watched window

    /// Shows Apple's picker. Picking another window takes the place of the first.
    func watchWindow() async {
        notice = nil
        do {
            guard let picked = try await services.watcher.pickWindow() else { return }
            // Stop can be pressed while the picker is open.
            guard !isStopping else { return await services.watcher.stop() }
            let stream = try await services.watcher.start(
                saveTo: services.folder.screens(for: id), clock: { [time] in time.ms })
            guard !isStopping else { return await services.watcher.stop() }
            let earlier = watching
            window = picked
            watching = Task {
                // The earlier window's last event must not end this one.
                await earlier?.value
                window = picked
                for await event in stream { await handle(event) }
            }
        } catch {
            notice = error.localizedDescription
        }
    }

    func stopWatching() async {
        await services.watcher.stop()
        await watching?.value
        window = nil
    }

    func delete(_ screen: Screen) async {
        do {
            if let path = screen.imagePath { try await services.watcher.deleteScreen(at: path) }
            try await services.store.deleteScreen(screen.id)
            screens.removeAll { $0.id == screen.id }
        } catch { notice = "That screen could not be deleted. Try again." }
    }

    private func handle(_ event: WatchEvent) async {
        switch event {
        case .saved(let screen):
            do { screens.append(try await services.store.addScreen(screen, to: id)) } catch {
                // A picture nothing points to would never be cleaned up.
                try? await services.watcher.deleteScreen(at: screen.imagePath)
                problems.insert(.saveFailed)
            }
        case .dropped(let path):
            guard let screen = screens.first(where: { $0.imagePath == path }) else { return }
            try? await services.store.deleteScreen(screen.id)
            screens.removeAll { $0.id == screen.id }
        case .stopped(let reason):
            window = nil
            switch reason {
            case .asked: break
            case .windowClosed: notice = "The window closed, so Goatola stopped watching it."
            case .permissionDenied:
                notice = "macOS did not let Goatola see the window. Turn on Screen Recording for Goatola in System Settings."
            }
        }
    }
}

extension TemplateVersion {
    /// The part to use without asking.
    var fixedPart: MyPart? {
        switch myPart {
        case .interviewer: .interviewer
        case .candidate: .candidate
        case .askEachTime, .none: nil
        }
    }
}
