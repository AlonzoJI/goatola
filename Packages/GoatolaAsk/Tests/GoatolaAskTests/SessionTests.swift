import Foundation
import GoatolaKit
import Testing

@testable import GoatolaAsk

private let id = Sample.live.id

@MainActor private func ask(_ store: FakeMeetingStore, _ agent: any AskAgent) -> AskSession {
    AskSession(meetingID: id, store: store) { agent }
}

/// Watches until the first value is in.
@MainActor private func load(_ session: AskSession) async throws -> Task<Void, Never> {
    let task = Task { await session.watch() }
    for _ in 0..<500 where !session.hasLoaded { try await Task.sleep(for: .milliseconds(5)) }
    try #require(session.hasLoaded)
    return task
}

@MainActor @Suite struct Asking {
    @Test func savesTheAnswerAndLeavesTheNotesAlone() async throws {
        var meeting = Sample.live
        meeting.questions = []
        let store = FakeMeetingStore(meetings: [meeting])
        let session = ask(store, FakeAskAgent())
        await session.ask(" Did they give a price? ", searchWeb: true)
        #expect(session.questions.map(\.question) == ["Did they give a price?"])
        #expect(session.pending == nil && session.failure == nil)
        #expect(await store.detail(id)?.notes == meeting.notes)
    }

    @Test func aFailureCanBeTriedAgain() async throws {
        let store = FakeMeetingStore(meetings: [Sample.live])
        let api = FakeAPI(.failure(.timedOut), Reply.meeting(.openAI, "Yes.", [("transcript", 1)]))
        let session = ask(store, api.agent(.openAI))
        await session.ask("Is it on?", heardAtMs: 5, searchWeb: false)
        #expect(session.failure?.error as? NoteWriterError == .timedOut)
        #expect(await store.detail(id)?.questions.count == 2)
        await session.tryAgain()
        #expect(session.failure == nil)
        #expect(session.questions.last?.atMs == 5)
    }

    @Test func heardWordsAreOnlySearchedAfterJaredAgrees() async throws {
        let store = FakeMeetingStore(meetings: [Sample.live])
        let api = FakeAPI(
            Reply.notInMeeting(.openAI), Reply.notInMeeting(.openAI), Reply.web(.openAI, "An answer."))
        let session = ask(store, api.agent(.openAI))
        await session.ask("Did Acme really lose 4 million dollars?", heardAtMs: 5, searchWeb: true)
        #expect(api.requests.count == 1)
        #expect(session.waitingToSearch?.question == "Did Acme really lose 4 million dollars?")
        #expect(await store.detail(id)?.questions.count == 2)

        await session.searchForHeard()
        #expect(api.requests.count == 3)
        #expect(session.waitingToSearch == nil)
        #expect(await store.detail(id)?.questions.last?.answer == "An answer.")
    }

    @Test func aRealInterviewStaysClosedUntilRecordingStops() async throws {
        let store = FakeMeetingStore(meetings: [realInterview])
        let api = FakeAPI(Reply.meeting(.openAI, "Yes.", [("transcript", 1)]))
        let session = ask(store, api.agent(.openAI))
        let watching = try await load(session)
        defer { watching.cancel() }
        #expect(!session.isOpen)
        #expect(session.questions.isEmpty && session.suggestions.isEmpty)
        await session.ask("What should I say?", searchWeb: true)
        #expect(session.failure?.error as? AskError == .closedWhileRecording)
        #expect(api.requests.isEmpty)

        var meeting = realInterview.meeting
        meeting.status = .transcribing
        await store.save(meeting, guests: nil)
        await session.ask("How did it go?", searchWeb: true)
        #expect(session.isOpen)
        #expect(session.questions.last?.answer == "Yes.")
    }

    @Test func aFinishedMeetingIsClosedTooWhileARealInterviewRecords() async throws {
        let store = FakeMeetingStore(meetings: [Sample.meeting, realInterview])
        let api = FakeAPI(Reply.meeting(.openAI, "Yes.", [("transcript", 1)]))
        let session = AskSession(meetingID: Sample.meeting.id, store: store) { api.agent(.openAI) }
        let watching = try await load(session)
        defer { watching.cancel() }
        #expect(!session.isOpen && session.suggestions.isEmpty)
        await session.ask("How would you size the market?", searchWeb: true)
        #expect(session.failure?.error as? AskError == .closedWhileRecording)
        #expect(api.requests.isEmpty)

        var meeting = realInterview.meeting
        meeting.status = .transcribing
        await store.save(meeting, guests: nil)
        for _ in 0..<200 where !session.isOpen { try await Task.sleep(for: .milliseconds(5)) }
        #expect(session.isOpen)
    }

    @Test func aRealInterviewStaysClosedAfterACrashOrAnotherTemplate() {
        var detail = realInterview
        detail.meeting.status = .interrupted
        #expect(!detail.isAskOpen)
        detail = Sample.live
        #expect(detail.isAskOpen)
        detail.meeting.askStaysClosed = true
        #expect(!detail.isAskOpen)
        detail.meeting.status = .transcribing
        #expect(detail.isAskOpen)
    }

    @Test func anAnswerThatArrivesAfterAskClosesIsDropped() async throws {
        let store = FakeMeetingStore(meetings: [Sample.live])
        let session = ask(store, SwitchingAgent(store: store))
        await session.ask("What should I say?", searchWeb: true)
        #expect(session.failure?.error as? AskError == .closedWhileRecording)
        #expect(await store.detail(id)?.questions.count == 2)
    }

    @Test func offersTheNewestHeardQuestionsOnce() async throws {
        let store = FakeMeetingStore(meetings: [Sample.live])
        let session = ask(store, FakeAPI(Reply.meeting(.openAI, "Free.", [("transcript", 1)])).agent(.openAI))
        let watching = try await load(session)
        defer { watching.cancel() }
        for _ in 0..<200 where session.suggestions.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        #expect(session.suggestions.map(\.text) == ["What are people using today?", "How would you price it?"])
        await session.ask("How would you price it?", heardAtMs: 1_094_000, searchWeb: false)
        #expect(!session.suggestions.contains { $0.text == "How would you price it?" })
    }
}

/// Jared picks the real interview template while the answer is on its way.
private struct SwitchingAgent: AskAgent {
    let store: FakeMeetingStore
    func answer(_ request: AskRequest) async throws -> Answer {
        await store.save(realInterview.meeting, guests: nil)
        return Answer(text: "Say this.", sources: [.note(blockID: "raw-1")])
    }
    func heardQuestions(in segments: [Segment]) async throws -> [HeardQuestion] { [] }
}

@MainActor @Suite struct AddingToNotes {
    let question = Sample.liveQuestions[0]
    let line = "Did they give a price? Not yet. They want a free tier, then a monthly price after testing options."

    @Test func whileRecordingTheAnswerWaitsForTheFinishedNote() async throws {
        let store = FakeMeetingStore(meetings: [Sample.live])
        let session = ask(store, FakeAskAgent())
        let watching = try await load(session)
        defer { watching.cancel() }
        #expect(!session.isInNotes(question))
        await session.addToNotes(question)
        await session.addToNotes(question)
        #expect(session.isInNotes(question) && session.addsToNoteLater)
        let detail = try #require(await store.detail(id))
        #expect(detail.notes == Sample.live.notes)

        let note = detail.addingAnswers(to: Sample.note)
        let added = try #require(note.blocks.last)
        #expect(added.text == line && added.author == .ai && !added.segmentIDs.isEmpty)
        #expect(note.blocks.count == Sample.note.blocks.count + 2)
    }

    @Test func aWebAnswerNamesItsSiteAndStaysTheModelsWords() {
        var detail = Sample.live
        detail.questions[1].isInNotes = true
        let added = detail.addingAnswers(to: Sample.note).blocks.last
        #expect(added?.author == .ai)
        #expect(added?.text.hasSuffix("(intercom.com)") == true)
    }

    @Test func anEmptyRewriteIsNotFilledWithAnswers() {
        var detail = Sample.meeting
        detail.questions = [Question(id: 1, meetingID: detail.id, question: "Q?", answer: "A.", isInNotes: true)]
        #expect(detail.addingAnswers(to: NoteDocument(summary: "", blocks: [])).blocks.isEmpty)
    }

    @Test func inAFinishedNoteItIsAnEdit() async throws {
        let store = FakeMeetingStore(meetings: [Sample.meeting])
        let session = AskSession(meetingID: Sample.meeting.id, store: store) { FakeAskAgent() }
        let watching = try await load(session)
        defer { watching.cancel() }
        await session.addToNotes(question)
        let notes = try #require(await store.detail(Sample.meeting.id)?.notes)
        #expect(notes.raw == Sample.rawNotes)
        #expect(notes.enhanced == Sample.note)
        let added = try #require(notes.edited?.blocks.last)
        #expect(added.text == line && added.author == .ai && !added.segmentIDs.isEmpty)
        #expect(notes.edited?.blocks.dropLast(2) == Sample.note.blocks[...])
    }
}

@MainActor @Suite struct Fixing {
    let store = FakeMeetingStore(meetings: [Sample.live])
    let segments = Sample.live.segments

    private func session() -> CorrectionSession {
        CorrectionSession(meetingID: id, store: store, delay: .zero) { FakeTranscriptCorrector() }
    }

    private func text(_ segment: Segment.ID) async -> Segment? { await store.detail(id)?.segments.first { $0.id == segment } }

    private func found(_ session: CorrectionSession) throws -> [Correction] {
        guard case .found(let corrections) = session.phase else {
            Issue.record("Nothing was found")
            return []
        }
        return corrections
    }

    @Test(arguments: [CorrectionScope.onlyHere, .everywhere]) func fixesAndUndoes(scope: CorrectionScope) async throws {
        let session = session()
        session.select(Sample.misheardSegmentID, in: segments)
        await session.looked()
        let corrections = try found(session)
        #expect(session.chosen.count == 3)
        await session.fix(corrections, scope)
        #expect(await text(Sample.misheardSegmentID)?.correctedText == "Mostly Supperly, but nobody opens it after week two. I would score both ideas with RICE first.")
        #expect(await text(Sample.misheardSegmentID)?.text.contains("supper lee") == true)
        #expect(await store.wordList().map(\.correct).sorted() == ["RICE", "Supperly", "week two"])

        await session.undo()
        #expect(await store.detail(id)?.segments == segments)
        #expect(await store.wordList().isEmpty)
        #expect(session.lastFix == nil)
    }

    @Test func oneNameForAnotherIsNotTicked() async throws {
        let line = Segment(id: 1, meetingID: id, source: .mic, startMs: 0, endMs: 1, text: "Shivon likes rice")
        let api = FakeAPI(
            Reply.structured(
                .openAI,
                [
                    "fixes": [
                        ["line": 1, "heard": "Shivon", "suggested": "Siobhan"], ["line": 1, "heard": "rice", "suggested": "RICE"],
                    ]
                ]))
        var meeting = Sample.live
        meeting.segments = [line]
        let store = FakeMeetingStore(meetings: [meeting])
        let session = CorrectionSession(meetingID: id, store: store, delay: .zero) {
            ModelTranscriptCorrector(model: api.model(.openAI))
        }
        session.select(1, in: [line])
        await session.looked()
        #expect(try found(session).map(\.suggested) == ["Siobhan", "RICE"])
        #expect(session.chosen == ["1-rice"])
    }

    @Test func undoGoesBackOneFixAtATime() async throws {
        await store.saveWord(WordFix(heard: "rice", correct: "Rice"))
        let session = session()
        let all = Sample.corrections
        await session.fix([all[0]], .onlyHere)
        await session.fix([all[2]], .everywhere)
        await session.undo()
        #expect(await text(Sample.misheardSegmentID)?.correctedText?.contains("Supperly") == true)
        #expect(await text(Sample.misheardSegmentID)?.correctedText?.contains("rice") == true)
        // What the list said before is back.
        #expect(await store.wordList().contains(WordFix(heard: "rice", correct: "Rice")))
        await session.undo()
        #expect(await text(Sample.misheardSegmentID)?.correctedText == nil)
    }

    @Test func anOldFixCanGoBackToTheFirstWords() async throws {
        await session().fix(Sample.corrections, .everywhere)
        let later = session()
        await later.useFirstWords(try #require(await store.detail(id)).segments)
        #expect(await store.detail(id)?.segments == segments)
        await later.undo()
        #expect(await text(Sample.misheardSegmentID)?.correctedText?.contains("Supperly") == true)
    }

    @Test func selectsLinesFromTheMouseAndTheKeyboard() {
        let session = session()
        session.move(by: -1, extending: false, in: segments)
        #expect(session.selection == [segments.last!.id])
        session.move(by: -1, extending: true, in: segments)
        #expect(session.selection == Set(segments.suffix(2).map(\.id)))
        session.select(segments[3].id, in: segments)
        session.select(segments[1].id, extending: true, in: segments)
        #expect(session.selection == Set(segments[1...3].map(\.id)))
        session.clear()
        #expect(session.selection.isEmpty)
    }
}
