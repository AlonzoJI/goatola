import GoatolaKit

/// What a note is made of, without what it says: which headings, in what order and how long.
struct NoteShape {
    struct Part {
        var key: String
        var headingID: String?
        /// Words in every line that was not typed during the meeting.
        var words = 0
        var blockIDs: [String] = []
        /// Set when the heading was typed by hand and may go into a template.
        var typedTitle: String?
    }

    static let nextSteps = StructureWords.key("Next steps")

    private(set) var parts: [Part] = []

    init(_ note: NoteDocument) {
        for block in note.blocks {
            switch block.kind {
            case .heading: open(block.text, block)
            case .line where block.author == .user:
                addLine(block)
            case .line: count(block)
            case .nextStep:
                if parts.last?.key != Self.nextSteps { openNextSteps() }
                count(block)
            }
        }
    }

    /// The note editor adds lines, not headings, so a typed line can be a heading in all but name.
    private mutating func addLine(_ block: NoteBlock) {
        if block.text.wordCount <= 3, StructureWords.title(from: block.text) != nil { return open(block.text, block) }
        if let colon = block.text.firstIndex(of: ":"), StructureWords.title(from: String(block.text[..<colon])) != nil {
            return open(String(block.text[..<colon]), block)
        }
        count(block)
    }

    private mutating func open(_ heading: String, _ block: NoteBlock) {
        let key = StructureWords.key(heading)
        guard !key.isEmpty else { return }
        parts.append(
            Part(key: key, headingID: block.id, typedTitle: block.author == .user ? StructureWords.title(from: heading) : nil))
    }

    /// The model picks its own heading for next steps, such as "For next time".
    private mutating func openNextSteps() {
        if let last = parts.last, last.blockIDs.isEmpty {
            parts[parts.count - 1].key = Self.nextSteps
        } else {
            parts.append(Part(key: Self.nextSteps))
        }
    }

    private mutating func count(_ block: NoteBlock) {
        if parts.isEmpty { parts.append(Part(key: "")) }
        parts[parts.count - 1].blockIDs.append(block.id)
        if block.rawLineID == nil { parts[parts.count - 1].words += block.text.wordCount }
    }

    func part(_ key: String) -> Part? { parts.first { $0.key == key } }
    func place(of key: String) -> Int? { parts.firstIndex { $0.key == key } }
}

extension String {
    var wordCount: Int { split(whereSeparator: \.isWhitespace).count }
}
