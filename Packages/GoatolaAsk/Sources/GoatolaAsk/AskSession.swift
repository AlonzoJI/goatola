import Foundation
import GoatolaKit
import Observation

/// Ask for one meeting: what was asked, what was heard and what is being looked up.
/// It checks for itself that Ask is open, so no screen can get an answer during a real interview.
@MainActor @Observable
public final class AskSession {
    public struct Pending: Sendable, Hashable {
        public var question: String
        public var heardAtMs: Int?
        public var searchesWeb: Bool
    }

    public struct Failure {
        public let asked: Pending
        public let error: any Error
    }

    public let meetingID: String
    public private(set) var detail: MeetingDetail?
    public private(set) var hasLoaded = false
    public private(set) var pending: Pending?
    public private(set) var failure: Failure?
    /// Something heard that the meeting did not answer. Someone else's words only go to a web search when Jared says so.
    public private(set) var waitingToSearch: Pending?
    /// Google's HTML for answers Gemini found just now, by question.
    public private(set) var searchSuggestions: [Question.ID: String] = [:]
    /// The answer that could not be added to the notes.
    public private(set) var notAdded: Question.ID?

    private var heard: [HeardQuestion] = []
    /// True while a real interview records, whichever meeting this is.
    private var isInterviewRecording = false
    private var added: Set<Question.ID> = []
    private let store: any MeetingStore
    private let makeAgent: @MainActor () throws -> any AskAgent
    private static let mostSuggestions = 2

    /// - Parameter agent: Called for each question, so a change in Settings counts at once.
    public init(meetingID: String, store: any MeetingStore, agent: @escaping @MainActor () throws -> any AskAgent) {
        self.meetingID = meetingID
        self.store = store
        makeAgent = agent
    }

    public var isOpen: Bool { !isInterviewRecording && detail?.isAskOpen ?? false }

    /// Empty while Ask is closed, even when something was asked earlier.
    public var questions: [Question] { isOpen ? detail?.questions ?? [] : [] }

    /// The newest questions heard that were not asked yet.
    public var suggestions: [HeardQuestion] {
        guard isOpen else { return [] }
        let asked = Set((questions.map(\.question) + [pending?.question].compactMap(\.self)).map { $0.lowercased() })
        return Array(heard.filter { !asked.contains($0.text.lowercased()) }.suffix(Self.mostSuggestions))
    }

    /// Follows the meeting until the task is cancelled.
    public func watch() async {
        async let interview: Void = watchForInterview()
        await watchMeeting()
        await interview
    }

    private func watchForInterview() async {
        do {
            for try await isRecording in store.watchRecordingWithAskClosed() { isInterviewRecording = isRecording }
        } catch { isInterviewRecording = true }
    }

    private func watchMeeting() async {
        do {
            for try await new in store.watchDetail(meetingID) {
                if !hasLoaded { isInterviewRecording = try await store.isRecordingWithAskClosed() }
                detail = new
                hasLoaded = true
                if let new, new.isAskOpen {
                    heard = (try? await makeAgent().heardQuestions(in: new.segments)) ?? []
                } else {
                    heard = []
                }
            }
        } catch { hasLoaded = true }
    }

    public func ask(_ question: String, heardAtMs: Int? = nil, searchWeb: Bool) async {
        await ask(question, heardAtMs: heardAtMs, searchWeb: searchWeb, mayExpose: heardAtMs == nil)
    }

    /// Only call this when Jared agrees to send the heard words to a web search.
    public func searchForHeard() async {
        guard let asked = waitingToSearch else { return }
        await ask(asked.question, heardAtMs: asked.heardAtMs, searchWeb: true, mayExpose: true)
    }

    public func leaveHeard() { waitingToSearch = nil }

    private func ask(_ question: String, heardAtMs: Int?, searchWeb: Bool, mayExpose: Bool) async {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, pending == nil else { return }
        let asked = Pending(question: question, heardAtMs: heardAtMs, searchesWeb: searchWeb)
        pending = asked
        failure = nil
        waitingToSearch = nil
        defer { pending = nil }
        do {
            // Read again, because the template could have changed a moment ago.
            let meeting = try await openMeeting()
            let request = AskRequest(question: question, meeting: meeting, searchWeb: searchWeb && mayExpose, heardAtMs: heardAtMs)
            let agent = try makeAgent()
            let reply =
                if let agent = agent as? MeetingAskAgent {
                    try await agent.reply(to: request)
                } else { AskReply(answer: try await agent.answer(request)) }
            // Drops an answer that arrives after Ask has closed.
            _ = try await openMeeting()
            if searchWeb, !mayExpose, reply.answer.foundNothing {
                waitingToSearch = asked
                return
            }
            let saved = try await store.addQuestion(question, atMs: heardAtMs, answer: reply.answer, to: meetingID)
            searchSuggestions[saved.id] = reply.searchSuggestions
            detail = try await store.detail(meetingID) ?? detail
        } catch {
            failure = Failure(asked: asked, error: error)
        }
    }

    public func tryAgain() async {
        guard let asked = failure?.asked else { return }
        await ask(asked.question, heardAtMs: asked.heardAtMs, searchWeb: asked.searchesWeb)
    }

    private func openMeeting() async throws -> MeetingDetail {
        guard let meeting = try await store.detail(meetingID) else { throw StoreError.notFound(meetingID) }
        guard meeting.isAskOpen, try await !store.isRecordingWithAskClosed() else { throw AskError.closedWhileRecording }
        return meeting
    }

    // MARK: Notes

    /// False while the note is being written, because the line would be missing from it.
    public var canAddToNotes: Bool {
        switch detail?.meeting.status {
        case .transcribing, .writing, nil: false
        case .recording, .interrupted, .transcribed, .finished, .noteFailed: true
        }
    }

    public func isInNotes(_ question: Question) -> Bool {
        if added.contains(question.id) { return true }
        guard let note = detail?.notes?.best else { return question.isInNotes }
        return note.blocks.contains { $0.text == AnswerLine.text(for: question) }
    }

    /// True until there is a finished note to show an added answer in.
    public var addsToNoteLater: Bool { detail?.notes?.best == nil }

    /// Only call this when Jared presses Add to notes. The raw notes never change, because the answer is not his words.
    public func addToNotes(_ question: Question) async {
        guard question.answer != nil, canAddToNotes, !isInNotes(question) else { return }
        added.insert(question.id)
        notAdded = nil
        do {
            if let note = try await store.detail(meetingID)?.notes?.best {
                try await store.saveEditedNote(AnswerLine.adding(question, to: note), for: meetingID)
            }
            // Also marked when there is a note, so the answer is still there after a rewrite.
            try await store.addToNotes(questionID: question.id)
        } catch {
            added.remove(question.id)
            notAdded = question.id
        }
    }
}

extension MeetingDetail {
    /// A new note with the answers Jared added. Call it on every note a model writes.
    public func addingAnswers(to note: NoteDocument) -> NoteDocument {
        // An empty note must stay empty, so the store can refuse it.
        if note.blocks.isEmpty, notes?.best?.blocks.isEmpty == false { return note }
        return questions.filter(\.isInNotes).reduce(note) { AnswerLine.adding($1, to: $0) }
    }
}

/// An answer as one line in the notes.
enum AnswerLine {
    static let heading = "Questions"

    /// The end of the line that names the web pages and videos it came from.
    static func origin(_ question: Question) -> String {
        sites(question.sources).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func text(for question: Question) -> String {
        [question.question, question.answer ?? "", sites(question.sources)].joined(separator: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// A line in a note can only link to moments in the meeting, so web pages and attached videos are named in the words.
    private static func sites(_ sources: [AnswerSource]) -> String {
        var names: [String] = []
        for source in sources {
            let name: String
            switch source {
            case .web(let title, let url):
                let host = url.host() ?? title
                // Gemini links go through Google first, and their title is the real site.
                name = host.hasSuffix("vertexaisearch.cloud.google.com") ? title : host.replacing(/^www\./, with: "")
            case .video(_, let title, let atMs): name = "the video \(title) at \(PromptText.clock(atMs))"
            case .transcript, .note, .screen: continue
            }
            if !names.contains(name) { names.append(name) }
        }
        return names.isEmpty ? "" : "(\(names.joined(separator: ", ")))"
    }

    /// Marked as the model's words, with the moments it came from. A line that is partly from a video gets none,
    /// because a link would say that all of it came from the meeting.
    static func adding(_ question: Question, to note: NoteDocument) -> NoteDocument {
        var note = note
        var line = NoteBlock(author: .ai, text: text(for: question))
        let isFromMeeting = !question.sources.contains(where: \.isOutsideTheMeeting)
        for source in question.sources where isFromMeeting {
            switch source {
            case .transcript(let id, _): line.segmentIDs.append(id)
            case .screen(let id, _): line.screenIDs.append(id)
            case .note, .video, .web: break
            }
        }
        if let start = note.blocks.lastIndex(where: { $0.kind == .heading && $0.author == .ai && $0.text == heading }) {
            let end = note.blocks[(start + 1)...].firstIndex { $0.kind == .heading } ?? note.blocks.endIndex
            note.blocks.insert(line, at: end)
        } else {
            note.blocks += [NoteBlock(author: .ai, kind: .heading, text: heading), line]
        }
        return note
    }
}

extension AnswerSource {
    var isOutsideTheMeeting: Bool {
        switch self {
        case .video, .web: true
        case .transcript, .screen, .note: false
        }
    }
}
