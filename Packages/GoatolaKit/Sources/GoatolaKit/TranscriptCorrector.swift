import Foundation

public struct CorrectionContext: Sendable, Hashable {
    /// The lines around the selection.
    public var nearby: [Segment]
    public var guests: [Guest]
    public var files: [TemplateFile]
    public var screens: [Screen]
    /// Checked first.
    public var wordList: [WordFix]

    public init(
        nearby: [Segment] = [], guests: [Guest] = [], files: [TemplateFile] = [],
        screens: [Screen] = [], wordList: [WordFix] = []
    ) {
        self.nearby = nearby
        self.guests = guests
        self.files = files
        self.screens = screens
        self.wordList = wordList
    }
}

public struct Correction: Sendable, Hashable, Identifiable {
    public var id: String
    public var segmentID: Int64
    public var heard: String
    public var suggested: String

    public init(id: String = UUID().uuidString, segmentID: Int64, heard: String, suggested: String) {
        self.id = id
        self.segmentID = segmentID
        self.heard = heard
        self.suggested = suggested
    }
}

public enum CorrectionScope: Sendable, Hashable {
    case onlyHere
    case everywhere
}

/// One change to a segment's corrected text. Undo writes `before` back.
public struct SegmentEdit: Sendable, Hashable {
    public var segmentID: Int64
    public var before: String?
    public var after: String?

    public init(segmentID: Int64, before: String?, after: String?) {
        self.segmentID = segmentID
        self.before = before
        self.after = after
    }
}

public protocol TranscriptCorrector: Sendable {
    /// Finds words that were misheard. Never changes what someone meant.
    func suggest(for segments: [Segment], context: CorrectionContext) async throws -> [Correction]
    /// Works out the edits without saving them. Pass the whole transcript for `everywhere`.
    func edits(for corrections: [Correction], scope: CorrectionScope, in segments: [Segment]) -> [SegmentEdit]
}
