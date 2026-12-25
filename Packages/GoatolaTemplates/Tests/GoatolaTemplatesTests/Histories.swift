import GoatolaKit

/// Made-up notes. Each heading holds one line of sixteen words unless told otherwise.
struct MadeUpNote {
    var id: String
    var part: MyPart?
    var written: NoteDocument
    var kept: NoteDocument

    static let line = "They walked through each step in turn and gave one clear reason for every choice they made"

    init(_ id: String, part: MyPart? = nil, headings: [String] = ["Product sense", "Strategy", "Metrics", "Strengths", "Areas to improve"]) {
        self.id = id
        self.part = part
        var blocks: [NoteBlock] = [
            NoteBlock(id: "raw", author: .user, text: "spoke fast", rawLineID: "raw-1")
        ]
        for (index, heading) in headings.enumerated() {
            blocks.append(NoteBlock(id: "h\(index)", author: .ai, kind: .heading, text: heading))
            blocks.append(NoteBlock(id: "l\(index)", author: .ai, text: Self.line, segmentIDs: [1]))
        }
        blocks.append(NoteBlock(id: "hn", author: .ai, kind: .heading, text: "For next time"))
        blocks.append(NoteBlock(id: "ln", author: .ai, kind: .nextStep, text: "Practice again", segmentIDs: [1]))
        written = NoteDocument(summary: "Good.", blocks: blocks)
        kept = written
    }

    var pair: NotePair { NotePair(meetingID: id, myPart: part, written: written, kept: kept) }

    private func changed(_ body: (inout [NoteBlock]) -> Void) -> Self {
        var copy = self
        body(&copy.kept.blocks)
        return copy
    }

    /// As the note editor does it: a new line, not a heading.
    func typing(_ text: String, under heading: String = "Areas to improve") -> Self {
        changed { blocks in
            let index = blocks.firstIndex { $0.text == heading }.map { $0 + 2 } ?? blocks.count
            blocks.insert(NoteBlock(author: .user, text: text), at: index)
        }
    }

    func cutting(_ heading: String) -> Self {
        changed { blocks in
            guard let index = blocks.firstIndex(where: { $0.text == heading }) else { return }
            blocks.removeSubrange(index...(index + 1))
        }
    }

    func moving(_ heading: String, before other: String) -> Self {
        changed { blocks in
            guard let from = blocks.firstIndex(where: { $0.text == heading }) else { return }
            let part = Array(blocks[from...(from + 1)])
            blocks.removeSubrange(from...(from + 1))
            let to = blocks.firstIndex { $0.text == other } ?? blocks.count
            blocks.insert(contentsOf: part, at: to)
        }
    }

    func rewording(under heading: String, to text: String) -> Self {
        changed { blocks in
            guard let index = blocks.firstIndex(where: { $0.text == heading }) else { return }
            blocks[index + 1].text = text
        }
    }

    func renaming(_ heading: String, to text: String) -> Self {
        changed { blocks in
            guard let index = blocks.firstIndex(where: { $0.text == heading }) else { return }
            blocks[index].text = text
        }
    }
}

func notes(_ count: Int, from first: Int = 1, part: MyPart? = .interviewer) -> [MadeUpNote] {
    (first..<(first + count)).map { MadeUpNote("m\($0)", part: part) }
}

extension [MadeUpNote] {
    /// Changes the first few and leaves the rest as the model wrote them.
    func changing(_ count: Int, _ body: (MadeUpNote) -> MadeUpNote) -> [NotePair] {
        enumerated().map { $0.offset < count ? body($0.element).pair : $0.element.pair }
    }
}

let mock = Sample.templateVersions[0]

func template(_ part: TemplatePart) -> TemplateVersion {
    var version = mock
    version.myPart = part
    return version
}
