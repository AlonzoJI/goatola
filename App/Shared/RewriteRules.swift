import GoatolaKit

/// When a finished note can be written again, and what that would lose.
enum RewriteRules {
    /// The name the import saves in place of a model.
    private static let granola = "Granola"

    /// An imported note can have nothing under it, and then a model has nothing to write from.
    static func canRewrite(_ detail: MeetingDetail) -> Bool {
        let typed = detail.notes?.raw.lines.contains { !$0.text.allSatisfy(\.isWhitespace) } ?? false
        return typed || !detail.segments.isEmpty || detail.screens.contains { $0.text?.isEmpty == false }
    }

    static func warning(for notes: MeetingNotes) -> String? {
        var words: [String] = []
        if notes.provider == nil, notes.model == granola {
            words.append("The summary from Granola will be replaced, and Goatola can't write it again.")
        }
        if notes.edited != nil { words.append("Your edits to this note will be lost when the new one is ready.") }
        guard !words.isEmpty else { return nil }
        return (words + ["What you typed in the meeting stays."]).joined(separator: " ")
    }
}
