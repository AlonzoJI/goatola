import Foundation
import GoatolaKit

/// Markdown read one line at a time, with bullets turned into indents.
struct OutlineLine: Equatable {
    var text: String
    var indent: Int
    var isBullet: Bool

    static func lines(in markdown: String) -> [OutlineLine] {
        // How far in each open level starts, so two, three or four spaces all count as one step.
        var levels: [Int] = []
        return markdown.withoutControls.split(whereSeparator: \.isNewline).compactMap { line in
            let space = line.prefix { $0 == " " || $0 == "\t" }
            var text = line.dropFirst(space.count)
            guard !text.allSatisfy(\.isWhitespace) else { return nil }
            let width = space.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
            while let last = levels.last, last >= width { levels.removeLast() }
            let indent = levels.count
            levels.append(width)
            let bullet = text.prefixMatch(of: /[-*+•](?:\s+|$)/)
            if let bullet { text = text[bullet.range.upperBound...] }
            guard !text.isEmpty else { return nil }
            return OutlineLine(
                text: text.trimmingCharacters(in: .whitespaces), indent: indent, isBullet: bullet != nil)
        }
    }
}

extension RawNotes {
    /// Every word stays as Jared typed it.
    init(markdown: String) {
        self.init(lines: OutlineLine.lines(in: markdown).map { RawLine(text: $0.text, indent: $0.indent) })
    }
}

extension NoteDocument {
    /// Granola's summary, then what Jared typed. The app shows only the note once there is one,
    /// so his own lines have to be in it.
    init(granolaSummary: String, typed: RawNotes) {
        var blocks = Self.blocks(granolaSummary)
        let lines = typed.lines.filter { !$0.text.isEmpty }
        if !blocks.isEmpty, !lines.isEmpty {
            blocks.append(NoteBlock(author: .ai, kind: .heading, text: "My notes"))
            blocks += lines.map { NoteBlock(author: .user, text: $0.text, indent: $0.indent, rawLineID: $0.id) }
        }
        // Granola has no one-sentence summary, and making one up would need a model.
        self.init(summary: "", blocks: blocks)
    }

    private static func blocks(_ markdown: String) -> [NoteBlock] {
        var isInNextSteps = false
        return OutlineLine.lines(in: markdown).compactMap { line in
            var text = line.text.replacing(/\*\*(.+?)\*\*/) { $0.1 }
            if !line.isBullet {
                if text.wholeMatch(of: /[-*_]{3,}/) != nil { return nil }
                if let marks = text.prefixMatch(of: /#{1,6}\s+/) {
                    text = String(text[marks.range.upperBound...])
                    let name = text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ": "))
                    isInNextSteps = ["next steps", "action items"].contains(name)
                    return NoteBlock(author: .ai, kind: .heading, text: text)
                }
            }
            var isDone = false
            var isStep = isInNextSteps && line.isBullet && line.indent == 0
            if line.isBullet, let box = text.prefixMatch(of: /\[([ xX])\]\s+/) {
                isDone = box.1 != " "
                isStep = true
                text = String(text[box.range.upperBound...])
            }
            return NoteBlock(
                author: .ai, kind: isStep ? .nextStep : .line, text: text, indent: line.indent, isDone: isDone)
        }
    }
}
