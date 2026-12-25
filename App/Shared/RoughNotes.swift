import GoatolaKit

/// Turns the text in the editor into typed lines and back.
enum RoughNotes {
    /// Text pasted from Windows ends its lines another way, and Swift sees that ending as one character.
    /// Lines that did not change keep their IDs, because a finished note points at them.
    static func lines(in text: String, replacing old: RawNotes) -> RawNotes {
        guard !text.isEmpty else { return RawNotes() }
        var new = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(line)
        var old = old.lines[...]
        var start = 0
        while start < new.count, let first = old.first, isSame(first, new[start]) {
            new[start].id = first.id
            old.removeFirst()
            start += 1
        }
        var end = new.count
        while end > start, let last = old.last, isSame(last, new[end - 1]) {
            new[end - 1].id = last.id
            old.removeLast()
            end -= 1
        }
        // What is left was edited in place, or added and removed.
        for (index, line) in zip(start..<end, old) { new[index].id = line.id }
        return RawNotes(lines: new)
    }

    static func text(of notes: RawNotes) -> String {
        notes.lines.map { String(repeating: "\t", count: $0.indent) + $0.text }.joined(separator: "\n")
    }

    private static func line(_ text: Substring) -> RawLine {
        var rest = text
        var indent = 0
        while true {
            if rest.hasPrefix("\t") {
                rest.removeFirst()
            } else if rest.hasPrefix("  ") {
                rest.removeFirst(2)
            } else {
                return RawLine(text: String(rest), indent: indent)
            }
            indent += 1
        }
    }

    private static func isSame(_ one: RawLine, _ other: RawLine) -> Bool {
        one.text == other.text && one.indent == other.indent
    }
}
