import Foundation
import GoatolaCalendar
import GoatolaKit
import GoatolaStore
import Synchronization
import Testing

@MainActor
struct VideoTests {
    private let store: SQLiteMeetingStore
    private let youTube = CountingFetcher()
    private let writer = RememberingWriter()
    private let app: AppModel
    private let id = Video.meetingID(for: "arj7oStGLkU")
    private let link = "https://youtu.be/arj7oStGLkU?t=30"

    init() throws {
        let folder = StoreFolder(
            root: .temporaryDirectory.appending(path: "goatola-\(UUID().uuidString)", directoryHint: .isDirectory))
        store = try SQLiteMeetingStore(folder: folder)
        let services = Services(
            store: store, folder: folder, recorder: FakeMeetingRecorder(), watcher: FakeWindowWatcher(),
            calendar: FakeCalendarReader(events: []), signIn: GoogleSignIn(secrets: EmptySecrets()), keys: FakeKeyStore(),
            videos: youTube, exporter: FakeMarkdownExporter(), writer: { [writer] _, _ in writer },
            asker: { _, _, _ in FakeAskAgent() }, corrector: { _, _, _ in FakeTranscriptCorrector() })
        app = AppModel(services: services, settings: AppSettings(try #require(UserDefaults(suiteName: "goatola-\(UUID().uuidString)"))))
        app.page = .library
    }

    private func saved() async throws -> MeetingDetail { try #require(try await store.detail(id)) }

    // MARK: Adding

    @Test func aLinkBecomesASavedVideo() async throws {
        try await app.addVideo(link)
        let detail = try await saved()
        #expect(app.page == .video(meetingID: id))
        #expect(detail.video?.channel == "Example Product School" && detail.video?.lang == "en")
        #expect(detail.meeting.status == .transcribed && detail.meeting.audioPath == nil && detail.guests.isEmpty)
        #expect(detail.template?.templateID == "video-notes" && detail.meeting.myPart == nil)
        #expect(detail.segments.map(\.text) == Sample.video.segments.map(\.text))
        let length = try #require(detail.meeting.endedAt).timeIntervalSince(detail.meeting.startedAt)
        #expect(abs(length - 534) < 0.01)
    }

    @Test func addingItAgainOpensTheOneAlreadyThere() async throws {
        try await app.addVideo(link)
        app.page = .library
        try await app.addVideo("arj7oStGLkU")
        #expect(app.page == .video(meetingID: id))
        #expect(youTube.asked == ["arj7oStGLkU"])
        await app.finisher.write(id)
        try await app.addVideo(link)
        #expect(app.page == .note(meetingID: id))
    }

    @Test func aPastedTranscriptOnlyAsksYouTubeForTheName() async throws {
        youTube.fail(with: .botCheck)
        try await app.addVideo(link, pasted: "0:00\nfirst words\n1:15\nlast words")
        let detail = try await saved()
        #expect(detail.segments.map(\.text) == ["first words", "last words"])
        #expect(detail.segments.map(\.startMs) == [0, 75_000])
        #expect(detail.meeting.title == "How to answer a product design question")
        #expect(youTube.asked.isEmpty)
    }

    @Test func aFailureAddsNothingAndSaysWhy() async throws {
        youTube.fail(with: .captionsOff)
        await #expect(throws: VideoFetchError.captionsOff) { try await app.addVideo(link) }
        await #expect(throws: VideoFetchError.notALink) { try await app.addVideo("https://vimeo.com/1") }
        await #expect(throws: VideoFetchError.noTimes) { try await app.addVideo(link, pasted: "no times here") }
        #expect(try await store.meetings(MeetingFilter()).isEmpty)
        #expect(app.page == .library)
        #expect(AppModel.videoWords(for: VideoFetchError.captionsOff).contains("captions turned off"))
        #expect(AppModel.videoWords(for: StoreError.emptyNote).contains("could not be saved"))
    }

    @Test func aVideoThatArrivesLateDoesNotTakeOverThePage() async throws {
        youTube.beforeAnswering { @MainActor [app] in app.page = .today }
        try await app.addVideo(link)
        #expect(app.page == .today)
        #expect(try await store.detail(id) != nil)
    }

    @Test func aTemplateAndAFolderChangedTogetherBothStay() async throws {
        try await app.addVideo(link)
        let lecture = try #require(try await store.templates().first { $0.id == "lecture" })
        async let template: Void = app.useTemplate(lecture, forVideo: id)
        async let folder: Void = app.move(id, toFolderNamed: "Interviews")
        _ = await (template, folder)
        let detail = try await saved()
        #expect(detail.meeting.templateID == "lecture" && detail.folder?.name == "Interviews")
    }

    // MARK: Watching

    @Test func aVideoOpensAtOnceUnlessAMeetingIsRecording() throws {
        var opened: [URL] = []
        let opener = VideoOpener { opened.append($0) }
        let link = Video.link(to: "arj7oStGLkU", atMs: 5_000)
        opener.watch(link, isRecording: false)
        #expect(opened == [link] && opener.waiting == nil)
        opener.watch(link, isRecording: true)
        #expect(opened.count == 1 && opener.waiting == link)
        opener.cancel()
        #expect(opened.count == 1 && opener.waiting == nil)
        opener.watch(link, isRecording: true)
        opener.openAnyway()
        #expect(opened.count == 2 && opener.waiting == nil)
    }

    // MARK: Notes

    @Test func roughNotesAreKeptWhenThePageClosesOrGoatolaQuits() async throws {
        try await app.addVideo(link)
        let draft = app.roughDraft(for: id)
        try await draft.load()
        #expect(draft.isLoaded && !draft.isUnsaved)
        draft.text = "goal first\n\tthen the user"
        #expect(app.hasUnsavedWork)
        #expect(app.roughDraft(for: id) === draft)
        #expect(await app.prepareToQuit())
        let first = try #require(try await saved().notes?.raw)
        #expect(first.lines.map(\.text) == ["goal first", "then the user"])
        #expect(!app.hasUnsavedWork)

        _ = app.roughDraft(for: "another")
        let again = app.roughDraft(for: id)
        try await again.load()
        #expect(again !== draft && again.text == "goal first\n\tthen the user" && !again.isUnsaved)
        again.text += "\nmore"
        #expect(await again.saveNow())
        #expect(try await saved().notes?.raw.lines.prefix(2).map(\.id) == first.lines.map(\.id))
    }

    @Test func theWriterIsToldItIsAVideo() async throws {
        try await app.addVideo(link)
        await app.finisher.write(id)
        let request = try #require(writer.requests.first)
        #expect(request.video?.videoID == "arj7oStGLkU" && request.contextVideos.isEmpty)
        #expect(request.template.templateID == "video-notes")
        #expect(try await saved().meeting.status == .finished)
    }

    @Test func attachedVideosReachTheWriterApartFromTheTranscript() async throws {
        try await app.addVideo(link)
        try await store.save(
            Meeting(id: "call", title: "Call", startedAt: .now, templateID: "mock-interview", templateVersion: 1, status: .transcribed),
            guests: nil)
        try await store.append(HeardSegment(source: .mic, startMs: 0, endMs: 900, text: "said", isFinal: true), to: "call")
        try await store.attachVideo(id, to: "call")
        await app.finisher.write("call")
        let request = try #require(writer.requests.first)
        #expect(request.contextVideos.map(\.meetingID) == [id])
        #expect(request.segments.map(\.text) == ["said"] && request.video == nil)
    }
}

private final class CountingFetcher: VideoFetcher {
    private struct State {
        var asked: [String] = []
        var error: VideoFetchError?
        var before: (@Sendable () async -> Void)?
    }
    private let state = Mutex(State())

    var asked: [String] { state.withLock { $0.asked } }
    func fail(with error: VideoFetchError) { state.withLock { $0.error = error } }
    func beforeAnswering(_ body: @escaping @Sendable () async -> Void) { state.withLock { $0.before = body } }

    func video(_ videoID: String) async throws -> FetchedVideo {
        let (error, before) = state.withLock { state in
            state.asked.append(videoID)
            return (state.error, state.before)
        }
        await before?()
        return try await FakeVideoFetcher(error: error).video(videoID)
    }

    func name(of videoID: String) async -> VideoName? { await FakeVideoFetcher().name(of: videoID) }
}

private final class RememberingWriter: NoteWriter {
    let provider = ModelProvider.openAI
    private let state = Mutex<[NoteRequest]>([])
    var requests: [NoteRequest] { state.withLock { $0 } }
    func models() async throws -> [ModelInfo] { [] }

    func write(_ request: NoteRequest, model: String) async throws -> NoteDocument {
        state.withLock { $0.append(request) }
        return NoteDocument(summary: "Done.", blocks: [])
    }
}

private struct EmptySecrets: SecretStore {
    func secret(_ name: Secret) -> Data? { nil }
    func setSecret(_ value: Data, for name: Secret) {}
    func removeSecret(_ name: Secret) {}
}
