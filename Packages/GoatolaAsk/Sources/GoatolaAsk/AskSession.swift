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
    /// Google's HTML for answers Gemini found just now, by question.
    public private(set) var searchSuggestions: [Question.ID: String] = [:]
    /// The answer that could not be added to the notes.
    public private(set) var notAdded: Question.ID?

    private var heard: [HeardQuestion] = []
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

    public var isOpen: Bool { detail?.isAskOpen ?? false }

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
        do {
            for try await new in store.watchDetail(meetingID) {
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
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, pending == nil else { return }
        let asked = Pending(question: question, heardAtMs: heardAtMs, searchesWeb: searchWeb)
        pending = asked
        failure = nil
        defer { pending = nil }
        do {
            // Read again, because the template could have changed a moment ago.
            let meeting = try await openMeeting()
            let request = AskRequest(question: question, meeting: meeting, searchWeb: searchWeb, heardAtMs: heardAtMs)
            let agent = try makeAgent()
            let reply =
                if let agent = agent as? MeetingAskAgent {
                    try await agent.reply(to: request)
                } else { AskReply(answer: try await agent.answer(request)) }
            // Drops an answer that arrives after Ask has closed.
            _ = try await openMeeting()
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
        guard meeting.isAskOpen else { throw AskError.closedWhileRecording }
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
        let line = AnswerLine.text(for: question)
        let notes = detail?.notes
        return notes?.raw.lines.contains { $0.text == line } == true
            || notes?.best?.blocks.contains { $0.text == line } == true
    }

    /// Only call this when Jared presses Add to notes.
    /// - Parameter type: Adds a line to the notes being typed. Needed while recording, when the editor holds the newest ones.
    public func addToNotes(_ question: Question, type: ((String) -> Void)?) async {
        guard question.answer != nil, canAddToNotes, !isInNotes(question) else { return }
        added.insert(question.id)
        notAdded = nil
        if let type { return type(AnswerLine.text(for: question)) }
        do {
            let notes = try await store.detail(meetingID)?.notes
            if let note = notes?.best {
                try await store.saveEditedNote(AnswerLine.adding(question, to: note), for: meetingID)
            } else {
                var raw = notes?.raw ?? RawNotes()
                raw.lines.append(RawLine(text: AnswerLine.text(for: question)))
                try await store.saveRawNotes(raw, for: meetingID)
            }
        } catch {
            added.remove(question.id)
            notAdded = question.id
        }
    }
}

/// An answer as one line in the notes.
enum AnswerLine {
    static let heading = "Questions"

    static func text(for question: Question) -> String {
        [question.question, question.answer ?? ""].joined(separator: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Marked as the model's words, with the moments it came from.
    static func adding(_ question: Question, to note: NoteDocument) -> NoteDocument {
        var note = note
        var line = NoteBlock(author: .ai, text: text(for: question))
        for source in question.sources {
            switch source {
            case .transcript(let id, _): line.segmentIDs.append(id)
            case .screen(let id, _): line.screenIDs.append(id)
            case .note, .web: break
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
