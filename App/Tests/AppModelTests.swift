import Foundation
import GoatolaCalendar
import GoatolaKit
import GoatolaStore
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
            signIn: GoogleSignIn(secrets: NoSecrets()), keys: FakeKeyStore(), exporter: FakeMarkdownExporter(),
            writer: { [writer] _, _ in writer })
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
    }

    private func meeting(_ id: String, _ status: MeetingStatus) -> Meeting {
        Meeting(
            id: id, title: id, startedAt: .now.addingTimeInterval(-3_600), status: status,
            audioPath: services.folder.recording(for: id).path(percentEncoded: false))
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
    }

    private let state = Mutex(State())

    var starts: Int { state.withLock { $0.starts } }
    func send(_ event: RecorderEvent) { state.withLock { _ = $0.stream?.yield(event) } }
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
        state.withLock { if !$0.holdsLastWords { $0.stream?.finish() } }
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
