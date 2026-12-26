import Foundation

public enum AnswerSource: Codable, Sendable, Hashable {
    case transcript(segmentID: Int64, atMs: Int)
    case note(blockID: String)
    case screen(id: Int64, atMs: Int)
    /// A moment in a video attached to the meeting. An answer about a video itself uses `transcript`.
    case video(videoID: String, title: String, atMs: Int)
    case web(title: String, url: URL)
}

/// A question that was asked and saved with its meeting.
public struct Question: Codable, Sendable, Hashable, Identifiable {
    public var id: Int64
    public var meetingID: String
    /// When it was heard. Nil when Jared typed it.
    public var atMs: Int?
    public var question: String
    public var answer: String?
    public var sources: [AnswerSource]
    /// True once Jared pressed Add to notes. The answer is a model's words, so it goes in the finished note and never
    /// in the raw notes.
    public var isInNotes: Bool

    public init(
        id: Int64, meetingID: String, atMs: Int? = nil, question: String, answer: String? = nil,
        sources: [AnswerSource] = [], isInNotes: Bool = false
    ) {
        self.id = id
        self.meetingID = meetingID
        self.atMs = atMs
        self.question = question
        self.answer = answer
        self.sources = sources
        self.isInNotes = isInNotes
    }
}

/// A question someone said out loud, offered as something to click.
public struct HeardQuestion: Sendable, Hashable {
    public var atMs: Int
    public var text: String

    public init(atMs: Int, text: String) {
        self.atMs = atMs
        self.text = text
    }
}

public struct AskRequest: Sendable, Hashable {
    public var question: String
    public var meeting: MeetingDetail
    public var searchWeb: Bool
    public var heardAtMs: Int?

    public init(question: String, meeting: MeetingDetail, searchWeb: Bool, heardAtMs: Int? = nil) {
        self.question = question
        self.meeting = meeting
        self.searchWeb = searchWeb
        self.heardAtMs = heardAtMs
    }
}

public struct Answer: Sendable, Hashable {
    public var text: String
    /// Empty only when nothing solid was found.
    public var sources: [AnswerSource]

    public var foundNothing: Bool { sources.isEmpty }

    public init(text: String, sources: [AnswerSource]) {
        self.text = text
        self.sources = sources
    }
}

public enum AskError: Error, Sendable, Hashable {
    /// The template keeps Ask closed until recording stops.
    case closedWhileRecording
}

public protocol AskAgent: Sendable {
    /// Must throw `closedWhileRecording` when `request.meeting.isAskOpen` is false.
    /// A web search gets only the question, never the transcript, notes or names.
    func answer(_ request: AskRequest) async throws -> Answer
    func heardQuestions(in segments: [Segment]) async throws -> [HeardQuestion]
}
