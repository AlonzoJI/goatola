import Foundation
import GoatolaCalendar
import GoatolaKit
import GoatolaStore
import SQLite3
import Synchronization
import Testing

@MainActor
struct AppModelTests {
    private let store: SQLiteMeetingStore
    private let recorder = TestRecorder()
    private let writer = TestWriter()
    private let calendar = FakeCalendarReader(events: [])
    private let services: Services
    private let settings: AppSettings
    private let app: AppModel

    init() throws {
        let folder = StoreFolder(
            root: .temporaryDirectory.appending(path: "goatola-\(UUID().uuidString)", directoryHint: .isDirectory))
        store = try SQLiteMeetingStore(folder: folder)
        services = Services(
            store: store, folder: folder, recorder: recorder, watcher: FakeWindowWatcher(), calendar: calendar,
            signIn: GoogleSignIn(secrets: NoSecrets()), keys: FakeKeyStore(), videos: FakeVideoFetcher(),
            exporter: FakeMarkdownExporter(),
            writer: { [writer] _, _ in writer }, asker: { _, _, _ in FakeAskAgent() },
            corrector: { _, _, _ in FakeTranscriptCorrector() })
        settings = AppSettings(try #require(UserDefaults(suiteName: "goatola-\(UUID().uuidString)")))
        app = AppModel(services: services, settings: settings)
    }

    private func said(_ text: String, _ seconds: Int, _ source: AudioSource = .mic, final: Bool = true) -> RecorderEvent {
        .segment(
            HeardSegment(source: source, startMs: seconds * 1_000, endMs: seconds * 1_000 + 900, text: text, isFinal: final))
    }

    private func detail(_ id: String) async throws -> MeetingDetail { try #require(try await store.detail(id)) }

    private func status(_ id: String, becomes status: MeetingStatus) async -> Bool {
        await eventually { try await self.store.detail(id)?.meeting.status == status && self.app.finisher.work[id] == nil }
    }

    // MARK: From Record to the note

    @Test func aMeetingIsRecordedAndOneRequestWritesItsNote() async throws {
        app.start()
        await app.record()
        let recording = try #require(app.recording)
        #expect(app.page == .live)
        #expect(try await detail(recording.id).meeting.status == .recording)
        recorder.send(said("hel", 1, final: false))
        #expect(await eventually { recording.drafts[.mic]?.text == "hel" })
        recorder.send(said("hello", 1))
        recorder.send(said("hi there", 2, .system))
        #expect(await eventually { recording.segments.count == 2 && recording.drafts.isEmpty })
        recording.notesText = "pricing\n\tno number"

        await app.stopRecording()
        #expect(app.recording == nil)
        #expect(app.page == .note(meetingID: recording.id))
        #expect(await status(recording.id, becomes: .finished))

        let saved = try await detail(recording.id)
        #expect(saved.segments.map(\.text) == ["hello", "hi there"])
        #expect(saved.notes?.raw.lines.map(\.text) == ["pricing", "no number"])
        #expect(saved.notes?.raw.lines.map(\.indent) == [0, 1])
        #expect(saved.notes?.enhanced != nil)
        #expect(saved.meeting.endedAt != nil)
        let requests = writer.requests
        #expect(requests.count == 1)
        #expect(requests.first?.segments.count == 2)
        #expect(requests.first?.raw == saved.notes?.raw)
    }

    @Test func anAddedAnswerIsInTheNoteAndNeverInTheRawNotes() async throws {
        await app.record()
        let recording = try #require(app.recording)
        recording.notesText = "pricing"
        let answer = Answer(text: "Ten dollars.", sources: [.note(blockID: "x")])
        let question = try await store.addQuestion("How much?", atMs: nil, answer: answer, to: recording.id)
        try await store.addToNotes(questionID: question.id)
        await app.stopRecording()
        #expect(await status(recording.id, becomes: .finished))
        let notes = try await detail(recording.id).notes
        #expect(notes?.raw.lines.map(\.text) == ["pricing"])
        #expect(notes?.enhanced?.blocks.last?.text == "How much? Ten dollars.")
        #expect(notes?.enhanced?.blocks.last?.author == .ai)
    }

    @Test func wordsHeardAfterStopStillReachTheNote() async throws {
        await app.record()
        let id = try #require(app.recording?.id)
        recorder.holdLastWords()
        await app.stopRecording()
        // Another meeting can begin while the last words are on their way.
        #expect(app.recording == nil)
        #expect(writer.requests.isEmpty)
        recorder.send(said("last words", 5))
        recorder.endStream()
        #expect(await status(id, becomes: .finished))
        #expect(writer.requests.first?.segments.map(\.text) == ["last words"])
    }

    @Test func aFailedNoteKeepsEverythingAndCanBeTriedAgain() async throws {
        writer.fail(with: .offline)
        await app.record()
        let recording = try #require(app.recording)
        recorder.send(said("hello", 1))
        recording.notesText = "keep me"
        #expect(await eventually { recording.segments.count == 1 })
        await app.stopRecording()
        #expect(await status(recording.id, becomes: .noteFailed))
        #expect(app.finisher.failures[recording.id]?.contains("could not be reached") == true)
        let kept = try await detail(recording.id)
        #expect(kept.segments.count == 1)
        #expect(kept.notes?.raw.lines.map(\.text) == ["keep me"])
        #expect(kept.notes?.enhanced == nil)

        writer.fail(with: nil)
        await app.finisher.write(recording.id)
        #expect(try await detail(recording.id).meeting.status == .finished)
        #expect(app.finisher.failures[recording.id] == nil)
        #expect(try await detail(recording.id).notes?.raw == kept.notes?.raw)
    }

    @Test func withoutASpeechModelTheTranscriptComesFromTheAudioAfterwards() async throws {
        recorder.setFiles([said("from the file", 1)])
        await app.record()
        let id = try #require(app.recording?.id)
        recorder.send(.error(.modelUnavailable))
        #expect(await eventually { app.recording?.problems.contains(.modelUnavailable) == true })
        await app.stopRecording()
        #expect(await status(id, becomes: .finished))
        #expect(try await detail(id).segments.map(\.text) == ["from the file"])
    }

    @Test func aFailedStartLeavesNoEmptyMeeting() async throws {
        recorder.refuseToStart(.code(.micDenied))
        await app.record(sources: [.mic])
        #expect(app.recording == nil)
        #expect(app.notice?.contains("mic") == true)
        #expect(try await store.meetings(MeetingFilter()).isEmpty)
    }

    @Test func recordingTwiceNeverStopsTheFirst() async throws {
        await app.record()
        let first = try #require(app.recording?.id)
        await app.record(Sample.events[0])
        #expect(app.recording?.id == first)
        #expect(app.notice?.contains("still recording") == true)
        #expect(recorder.starts == 1)
    }

    @Test func oneTrackFailingIsShownUntilItComesBack() async throws {
        await app.record()
        let recording = try #require(app.recording)
        recorder.send(.error(.trackLost, source: .system))
        #expect(await eventually { recording.lostTracks == [.system] })
        recorder.send(.level(source: .system, rms: 0))
        #expect(await eventually { recording.lostTracks.isEmpty })
    }

    @Test func titleAndStatusChangesDoNotOverwriteEachOther() async throws {
        await app.record()
        let recording = try #require(app.recording)
        async let renamed: Void = recording.rename("Pricing call")
        async let chosen: Void = recording.choose(.interviewer)
        _ = await (renamed, chosen)
        await app.stopRecording()
        #expect(await status(recording.id, becomes: .finished))
        let meeting = try await detail(recording.id).meeting
        #expect(meeting.title == "Pricing call")
        #expect(meeting.myPart == .interviewer)
    }

    // MARK: Coming back after a quit

    @Test func aMeetingCutOffByACrashComesBackWithoutARequest() async throws {
        let lines = RawNotes(lines: [RawLine(text: "typed before the crash")])
        try await store.save(meeting("cut-off", .recording), guests: nil)
        try await store.append(HeardSegment(source: .mic, startMs: 0, endMs: 900, text: "early", isFinal: true), to: "cut-off")
        try await store.saveRawNotes(lines, for: "cut-off")
        recorder.setFiles([said("early", 0), said("and the rest", 60)])
        app.start()
        #expect(await status("cut-off", becomes: .transcribed))
        #expect(app.cutOff.map(\.id) == ["cut-off"])
        let back = try await detail("cut-off")
        #expect(back.segments.map(\.text) == ["early", "and the rest"])
        #expect(back.notes?.raw == lines)
        #expect(back.meeting.endedAt?.timeIntervalSince(back.meeting.startedAt).rounded() == 61)
        #expect(writer.requests.isEmpty)
    }

    @Test func aCorrectionMadeBeforeAQuitReachesTheNote() async throws {
        try await store.save(meeting("stopped", .transcribing), guests: nil)
        let early = HeardSegment(source: .mic, startMs: 1_000, endMs: 1_900, text: "we tried supper lee", isFinal: true)
        let line = try await store.append(early, to: "stopped")
        try await store.setCorrections([line.id: "we tried Supperly"])
        recorder.setFiles([said("we tried supper lee", 1), said("and the rest", 60)])
        app.start()
        #expect(await status("stopped", becomes: .finished))
        #expect(writer.requests.first?.segments.map(\.bestText) == ["we tried Supperly", "and the rest"])
    }

    @Test func missingAudioNeverErasesWordsThatWereSaved() async throws {
        try await store.save(meeting("no-audio", .recording), guests: nil)
        try await store.append(HeardSegment(source: .mic, startMs: 0, endMs: 900, text: "early", isFinal: true), to: "no-audio")
        recorder.failFiles(CocoaError(.fileNoSuchFile))
        app.start()
        #expect(await status("no-audio", becomes: .transcribed))
        #expect(try await detail("no-audio").segments.map(\.text) == ["early"])
    }

    @Test func aQuitWhileWritingOffersToTryAgain() async throws {
        try await store.save(meeting("stopped", .transcribing), guests: nil)
        try await store.save(meeting("half-written", .writing), guests: nil)
        recorder.setFiles([said("words", 1)])
        app.start()
        #expect(await status("stopped", becomes: .finished))
        #expect(try await detail("half-written").meeting.status == .noteFailed)
    }

    @Test func aFailedTranscriptKeepsTheAudioAndItsStatus() async throws {
        try await store.save(meeting("cut-off", .recording), guests: nil)
        recorder.failFiles(RecorderFailure.code(.modelUnavailable))
        app.start()
        #expect(await eventually { app.finisher.failures["cut-off"] != nil })
        #expect(try await detail("cut-off").meeting.status == .interrupted)
        // The screen offers Setup until the next try.
        #expect(app.finisher.needsSpeechModel == ["cut-off"])
        recorder.failFiles(CocoaError(.fileReadUnknown))
        await app.finisher.transcribe("cut-off", thenWrite: false)
        #expect(app.finisher.needsSpeechModel.isEmpty)
    }

    private func meeting(_ id: String, _ status: MeetingStatus) -> Meeting {
        Meeting(
            id: id, title: id, startedAt: .now.addingTimeInterval(-3_600), status: status,
            audioPath: services.folder.recording(for: id).path(percentEncoded: false))
    }

    // MARK: Quitting and a full disk

    @Test func quittingWaitsForAStopThatIsAlreadyUnderWay() async throws {
        await app.record()
        recorder.stopSlowly()
        async let pressed: Void = app.stopRecording()
        #expect(await eventually { app.recording?.isStopping == true })
        #expect(await app.prepareToQuit())
        #expect(app.recording == nil)
        #expect(recorder.finishedStops == 1)
        await pressed
    }

    @Test func quittingLeavesTheNoteForTheNextLaunch() async throws {
        await app.record()
        let recording = try #require(app.recording)
        recording.notesText = "typed just before quitting"
        #expect(await app.prepareToQuit())
        let saved = try await detail(recording.id)
        #expect(saved.meeting.status == .transcribing)
        #expect(saved.notes?.raw.lines.map(\.text) == ["typed just before quitting"])
        #expect(writer.requests.isEmpty)
        app.stayOpen()
        #expect(await status(recording.id, becomes: .finished))
    }

    @Test func nothingIsLostWhileTheLibraryCannotSave() async throws {
        await app.record()
        let recording = try #require(app.recording)
        try await store.setFull(true)
        recording.notesText = "typed on a full disk"
        await recording.rename("Renamed on a full disk")
        #expect(recording.problems.contains(.saveFailed))
        #expect(recording.meeting.title == "Renamed on a full disk")
        await app.stopRecording()
        #expect(await eventually { app.finisher.failures[recording.id] != nil })
        #expect(app.hasUnsavedWork)
        #expect(await app.prepareToQuit() == false)

        try await store.setFull(false)
        await app.finisher.transcribe(recording.id, thenWrite: true)
        #expect(await status(recording.id, becomes: .finished))
        let saved = try await detail(recording.id)
        #expect(saved.meeting.title == "Renamed on a full disk")
        #expect(saved.notes?.raw.lines.map(\.text) == ["typed on a full disk"])
        #expect(!app.hasUnsavedWork)
    }

    @Test func savingANoteDoesNotHideThatAudioIsFailing() async throws {
        await app.record()
        let recording = try #require(app.recording)
        recorder.send(.error(.saveFailed, source: .mic))
        #expect(await eventually { recording.problems.contains(.saveFailed) })
        recording.notesText = "still typing"
        try await recording.saveNotesNow()
        await recording.rename("Still saving")
        #expect(recording.problems.contains(.saveFailed))
        recorder.send(.level(source: .system, rms: 0.1))
        #expect(await eventually { recording.levels[.system] == 0.1 })
        #expect(recording.problems.contains(.saveFailed))
        recorder.send(.level(source: .mic, rms: 0.1))
        #expect(await eventually { !recording.problems.contains(.saveFailed) })
    }

    @Test func theFullDiskWarningEndsWhenBothTracksSaveAgain() async throws {
        await app.record()
        let recording = try #require(app.recording)
        recorder.send(.error(.diskFull))
        recorder.send(.level(source: .system, rms: 0))
        recorder.send(.level(source: .system, rms: 0.1))
        #expect(await eventually { recording.levels[.system] == 0.1 })
        #expect(recording.problems.contains(.diskFull))
        recorder.send(.level(source: .mic, rms: 0.1))
        #expect(await eventually { !recording.problems.contains(.diskFull) })
    }

    @Test func editsThatCouldNotBeSavedAreThereWhenThePageOpensAgain() async throws {
        try await store.save(meeting("edited", .finished), guests: nil)
        let note = NoteDocument(summary: "First.", blocks: [])
        try await store.saveEnhancedNote(note, provider: .openAI, model: "m", for: "edited")
        let draft = app.draft(for: "edited")
        draft.show(note)
        try await store.setFull(true)
        draft.change { $0.summary = "Second." }
        #expect(await app.prepareToQuit() == false)
        #expect(app.draft(for: "edited") === draft)
        try await store.setFull(false)
        #expect(await app.prepareToQuit())
        #expect(try await detail("edited").notes?.edited?.summary == "Second.")
    }

    // MARK: Settings and folders

    @Test func aKeyIsOnlySentToTheHostItWasSavedFor() throws {
        func sent() throws -> String? {
            try AddressKeys(keys: services.keys, address: settings.compatibleURL, savedFor: settings.compatibleKeyOrigin)
                .key(for: .compatible)
        }
        #expect(throws: KeyProblem.self) { try app.saveKey("made-up", for: .compatible) }
        settings.compatibleAddress = "https://one.example/v1"
        #expect(try sent() == nil)
        try app.saveKey("made-up", for: .compatible)
        #expect(try sent() == "made-up")
        settings.compatibleAddress = "https://ONE.example:443/v2/chat/completions"
        #expect(try sent() == "made-up")
        for other in ["https://two.example/v1", "http://one.example/v1", "https://one.example:8443/v1", "https://one.example.two.example"] {
            settings.compatibleAddress = other
            #expect(try sent() == nil)
            #expect(try !app.savedKeys().contains(.compatible))
            #expect(try app.otherKeyHost() == "one.example")
        }
        try app.saveKey("also-made-up", for: .compatible)
        #expect(try sent() == "also-made-up")
        #expect(try app.otherKeyHost() == nil)
    }

    @Test func aKeyFromBeforeBelongsToTheAddressInUseOnce() throws {
        let defaults = try #require(UserDefaults(suiteName: "goatola-\(UUID().uuidString)"))
        defaults.set("https://one.example/v1", forKey: "compatibleAddress")
        #expect(AppSettings(defaults).compatibleKeyOrigin == "https://one.example:443")
        defaults.set("https://two.example/v1", forKey: "compatibleAddress")
        #expect(AppSettings(defaults).compatibleKeyOrigin == "https://one.example:443")
    }

    @Test func newSettingsAreKept() throws {
        let name = "goatola-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        let first = AppSettings(defaults)
        #expect(first.keepDays == 7)
        #expect(first.offersToWatch)
        first.keepDays = 30
        first.offersToWatch = false
        #expect(AppSettings(defaults).keepDays == 30)
        #expect(!AppSettings(defaults).offersToWatch)
        defaults.set(-3, forKey: "keepDays")
        #expect(AppSettings(defaults).keepDays == 7)
    }

    @Test(arguments: [(3, false), (14, true)]) func theDailyCleanupUsesTheSavedNumberOfDays(days: Int, keepsAudio: Bool) async throws {
        var old = meeting("ten-days", .finished)
        old.startedAt = .now.addingTimeInterval(-10 * 86_400)
        try await store.save(old, guests: nil)
        try await store.save(meeting("new", .finished), guests: nil)
        settings.keepDays = days
        app.start()
        if keepsAudio {
            try await Task.sleep(for: .milliseconds(300))
            #expect(try await detail("ten-days").meeting.audioPath != nil)
        } else {
            #expect(await eventually { try await self.store.detail("ten-days")?.meeting.audioPath == nil })
        }
        #expect(try await detail("new").meeting.audioPath != nil)
    }

    @Test func aMeetingMovesBetweenFolders() async throws {
        try await store.save(meeting("one", .finished), guests: nil)
        try await store.save(meeting("two", .finished), guests: nil)
        await app.move("one", toFolderNamed: " Interviews ")
        await app.move("two", toFolderNamed: "interviews")
        #expect(try await store.folders().map(\.name) == ["Interviews"])
        #expect(try await detail("two").folder?.name == "Interviews")
        await app.move("one", to: nil)
        #expect(try await detail("one").folder == nil)
        await app.move("one", toFolderNamed: "  ")
        #expect(try await store.folders().count == 1)
    }

    // MARK: Calendar

    @Test func aReminderFillsInTheMeetingAndTheLastChoice() async throws {
        var event = Sample.events[2]
        event.startsAt = .now.addingTimeInterval(60)
        event.endsAt = .now.addingTimeInterval(3_660)
        await calendar.setEvents([event])
        try await store.setWatchedCalendars(Sample.watchedCalendars)
        var last = meeting("last-week", .finished)
        last.seriesID = event.seriesID
        last.templateID = "mock-interview"
        last.templateVersion = 1
        try await store.save(last, guests: nil)
        app.start()
        calendar.tapRecord(event.id)
        #expect(await eventually { app.recording?.meeting.title == event.title && app.recording?.template?.templateID == "mock-interview" })
        let id = try #require(app.recording?.id)
        #expect(await eventually { try await self.store.detail(id)?.guests == event.guests })
        #expect(try await detail(id).meeting.templateID == "mock-interview")
    }

    @Test func aLateCalendarNeverReplacesTheTemplateJaredPicked() async throws {
        let event = Sample.events[2]
        var last = meeting("last-week", .finished)
        last.seriesID = event.seriesID
        last.templateID = "mock-interview"
        last.templateVersion = 1
        try await store.save(last, guests: nil)
        await app.record()
        let recording = try #require(app.recording)
        await recording.choose(try #require(try await store.templateVersions("real-interview").first))
        await recording.attach(event)
        let saved = try await detail(recording.id)
        #expect(saved.meeting.title == event.title)
        #expect(saved.meeting.templateID == "real-interview")
        #expect(!saved.isAskOpen)
    }

    @Test func switchingAwayFromARealInterviewKeepsAskClosed() async throws {
        await app.record()
        let recording = try #require(app.recording)
        #expect(try await detail(recording.id).isAskOpen)
        for template in ["real-interview", "general-meeting"] {
            await recording.choose(try #require(try await store.templateVersions(template).first))
            #expect(try await !detail(recording.id).isAskOpen)
        }
        #expect(try await detail(recording.id).meeting.templateID == "general-meeting")
        await app.stopRecording()
        #expect(try await detail(recording.id).isAskOpen)
    }

    @Test func nothingWatchedIsSaidPlainly() async throws {
        app.calendar.restart()
        #expect(await eventually { app.calendar.day(.now) == .nothingWatched })
        await app.calendar.setWatched(Sample.watchedCalendars)
        #expect(await eventually { app.calendar.day(.now) == .noMeetings })
    }

    // MARK: Markdown

    @Test func everyMeetingIsSavedToObsidianOnlyWhenAsked() async throws {
        settings.obsidianFolder = .temporaryDirectory
        settings.savesEveryMeeting = true
        await app.record()
        let recording = try #require(app.recording)
        recorder.send(said("hello", 1))
        await app.stopRecording()
        #expect(await status(recording.id, becomes: .finished))
        let path = try #require(try await detail(recording.id).meeting.exportPath)
        #expect(app.finisher.exports[recording.id] == .saved(path: path))
    }
}

@MainActor
struct RoughNotesTests {
    @Test func textSurvivesTheTripThroughLines() {
        let text = "pricing\n\tno number\n\n\t\tdeep  \nlast"
        #expect(RoughNotes.text(of: RoughNotes.lines(in: text, replacing: RawNotes())) == text)
        #expect(RoughNotes.lines(in: "", replacing: RawNotes()).lines.isEmpty)
    }

    @Test func textPastedFromWindowsBecomesSeparateLines() {
        let lines = RoughNotes.lines(in: "one\r\n\ttwo\r\nthree", replacing: RawNotes()).lines
        #expect(lines.map(\.text) == ["one", "two", "three"])
        #expect(lines.map(\.indent) == [0, 1, 0])
    }

    @Test func linesKeepTheirIDsWhileOthersChange() {
        let first = RoughNotes.lines(in: "one\ntwo\nthree", replacing: RawNotes())
        let added = RoughNotes.lines(in: "one\nnew\ntwo\nthree", replacing: first)
        #expect([added.lines[0].id, added.lines[2].id, added.lines[3].id] == first.lines.map(\.id))
        #expect(Set(added.lines.map(\.id)).count == 4)
        let edited = RoughNotes.lines(in: "one\ntwo more\nthree", replacing: first)
        #expect(edited.lines.map(\.id) == first.lines.map(\.id))
    }
}

/// Waits up to five seconds for something that happens on its own.
@MainActor
private func eventually(_ condition: () async throws -> Bool) async -> Bool {
    for _ in 0..<500 {
        if (try? await condition()) == true { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return false
}

extension SQLiteMeetingStore {
    /// Makes every save fail the way a full disk does, without filling one.
    fileprivate func setFull(_ isFull: Bool) async throws {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        try #require(sqlite3_open(folder.database.path, &db) == SQLITE_OK)
        sqlite3_busy_timeout(db, 5_000)
        for table in ["meetings", "notes", "segments"] {
            for action in ["INSERT", "UPDATE"] {
                let name = "full_\(table)_\(action)"
                let sql =
                    isFull
                    ? "CREATE TRIGGER \(name) BEFORE \(action) ON \(table) BEGIN SELECT RAISE(ABORT, 'full'); END"
                    : "DROP TRIGGER \(name)"
                try #require(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
            }
        }
    }
}

private struct NoSecrets: SecretStore {
    func secret(_ name: Secret) -> Data? { nil }
    func setSecret(_ value: Data, for name: Secret) {}
    func removeSecret(_ name: Secret) {}
}

private final class TestWriter: NoteWriter {
    let provider = ModelProvider.openAI
    private let state = Mutex<(requests: [NoteRequest], error: NoteWriterError?)>(([], nil))

    var requests: [NoteRequest] { state.withLock { $0.requests } }
    func fail(with error: NoteWriterError?) { state.withLock { $0.error = error } }

    func models() async throws -> [ModelInfo] { [] }

    func write(_ request: NoteRequest, model: String) async throws -> NoteDocument {
        let error = state.withLock {
            $0.requests.append(request)
            return $0.error
        }
        if let error { throw error }
        return NoteDocument(summary: "Done.", blocks: [])
    }
}

/// Says only what a test tells it to.
private final class TestRecorder: MeetingRecorder {
    private struct State {
        var stream: AsyncStream<RecorderEvent>.Continuation?
        var starts = 0
        var refusal: RecorderFailure?
        var holdsLastWords = false
        var files: [RecorderEvent] = []
        var filesError: (any Error)?
        var stopsSlowly = false
        var finishedStops = 0
    }

    private let state = Mutex(State())

    var starts: Int { state.withLock { $0.starts } }
    func send(_ event: RecorderEvent) { state.withLock { _ = $0.stream?.yield(event) } }
    func stopSlowly() { state.withLock { $0.stopsSlowly = true } }
    var finishedStops: Int { state.withLock { $0.finishedStops } }
    func holdLastWords() { state.withLock { $0.holdsLastWords = true } }
    func endStream() { state.withLock { $0.stream?.finish() } }
    func refuseToStart(_ failure: RecorderFailure) { state.withLock { $0.refusal = failure } }
    func setFiles(_ events: [RecorderEvent]) { state.withLock { $0.files = events } }
    func failFiles(_ error: any Error) { state.withLock { $0.filesError = error } }

    func prepareSpeechModel() -> AsyncThrowingStream<Double, any Error> { AsyncThrowingStream { $0.finish() } }
    func testMic() async throws -> Bool { true }
    func testSystemAudio() async throws -> Bool { true }

    func start(_ request: RecordingRequest) async throws -> AsyncStream<RecorderEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: RecorderEvent.self)
        try state.withLock {
            if let refusal = $0.refusal { throw refusal }
            $0.starts += 1
            $0.stream = continuation
        }
        return stream
    }

    func pause() async throws {}
    func resume() async throws {}

    func stop() async throws -> Int {
        if state.withLock({ $0.stopsSlowly }) { try await Task.sleep(for: .milliseconds(400)) }
        state.withLock {
            $0.finishedStops += 1
            if !$0.holdsLastWords { $0.stream?.finish() }
        }
        return 10_000
    }

    func finishTranscript(in folder: URL) -> AsyncThrowingStream<RecorderEvent, any Error> {
        AsyncThrowingStream { continuation in
            let (files, error) = state.withLock { ($0.files, $0.filesError) }
            for event in files { continuation.yield(event) }
            continuation.finish(throwing: error)
        }
    }
}
