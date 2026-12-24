import Foundation

public struct RawLine: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var text: String
    /// 0 for a top-level line, 1 for a line under it and so on.
    public var indent: Int

    public init(id: String = UUID().uuidString, text: String, indent: Int = 0) {
        self.id = id
        self.text = text
        self.indent = indent
    }
}

/// What Jared typed. A model never writes here.
public struct RawNotes: Codable, Sendable, Hashable {
    public var lines: [RawLine]

    public init(lines: [RawLine] = []) {
        self.lines = lines
    }
}

public enum NoteAuthor: String, Codable, Sendable {
    case user
    case ai
}

public enum NoteBlockKind: String, Codable, Sendable {
    case heading
    case line
    case nextStep
}

public struct NoteBlock: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var author: NoteAuthor
    public var kind: NoteBlockKind
    public var text: String
    public var indent: Int
    /// For `user` blocks, the typed line this must match word for word.
    public var rawLineID: String?
    /// For `ai` blocks, the block this follows on from. Nil when it stands alone.
    public var extendsBlockID: String?
    /// Where an `ai` block came from. An `ai` line needs at least one segment or screen.
    public var segmentIDs: [Int64]
    public var screenIDs: [Int64]
    /// Set only when someone said who would do it.
    public var owner: String?
    public var isDone: Bool

    public init(
        id: String = UUID().uuidString, author: NoteAuthor, kind: NoteBlockKind = .line,
        text: String, indent: Int = 0, rawLineID: String? = nil, extendsBlockID: String? = nil,
        segmentIDs: [Int64] = [], screenIDs: [Int64] = [], owner: String? = nil, isDone: Bool = false
    ) {
        self.id = id
        self.author = author
        self.kind = kind
        self.text = text
        self.indent = indent
        self.rawLineID = rawLineID
        self.extendsBlockID = extendsBlockID
        self.segmentIDs = segmentIDs
        self.screenIDs = screenIDs
        self.owner = owner
        self.isDone = isDone
    }
}

public struct NoteDocument: Codable, Sendable, Hashable {
    /// One sentence, shown as the gray half of the headline and in lists.
    public var summary: String
    /// In reading order.
    public var blocks: [NoteBlock]

    public init(summary: String, blocks: [NoteBlock]) {
        self.summary = summary
        self.blocks = blocks
    }
}

public struct MeetingNotes: Codable, Sendable, Hashable {
    public var meetingID: String
    public var raw: RawNotes
    /// What the model wrote.
    public var enhanced: NoteDocument?
    /// What Jared changed it to.
    public var edited: NoteDocument?
    public var provider: ModelProvider?
    public var model: String?
    public var updatedAt: Date

    /// The version to show and export.
    public var best: NoteDocument? { edited ?? enhanced }

    public init(
        meetingID: String, raw: RawNotes, enhanced: NoteDocument? = nil, edited: NoteDocument? = nil,
        provider: ModelProvider? = nil, model: String? = nil, updatedAt: Date
    ) {
        self.meetingID = meetingID
        self.raw = raw
        self.enhanced = enhanced
        self.edited = edited
        self.provider = provider
        self.model = model
        self.updatedAt = updatedAt
    }
}
