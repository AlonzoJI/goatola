import Foundation

/// The note a model wrote beside the version Jared kept.
public struct NotePair: Sendable, Hashable {
    public var meetingID: String
    public var myPart: MyPart?
    public var written: NoteDocument
    public var kept: NoteDocument

    public init(meetingID: String, myPart: MyPart?, written: NoteDocument, kept: NoteDocument) {
        self.meetingID = meetingID
        self.myPart = myPart
        self.written = written
        self.kept = kept
    }
}

/// Everything here learns the shape of notes. No name, quote or detail may reach a template.
public protocol TemplateLearner: Sendable {
    /// Suggests an edit seen in at least 3 of the last 10 notes. Skips anything already refused.
    /// Pass the notes newest first.
    func suggestions(for template: TemplateVersion, from notes: [NotePair], refused: [TemplateSuggestion]) async throws -> [TemplateSuggestion]
    /// Returns the changed version without saving it.
    func apply(_ change: TemplateChange, to version: TemplateVersion) -> TemplateVersion
    /// Builds a new template from notes Jared picked.
    func makeTemplate(from notes: [NoteDocument]) async throws -> TemplateVersion
}
