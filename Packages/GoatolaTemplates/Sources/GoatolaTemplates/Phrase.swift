import GoatolaKit

/// Every sentence Goatola can add to a template. They are all written here, so none can come from a meeting.
struct Phrase: Hashable {
    enum Kind: Hashable {
        // For one section
        case whenDiscussed, shorter, longer
        /// The section is only for one part.
        case only
        /// These name another section of the same template.
        case before(String), after(String)
        // For the persona
        case noteShorter, noteLonger, direct, softer, firstPerson
    }

    var kind: Kind
    /// Nil when it applies whatever part Jared played.
    var part: MyPart?

    var text: String {
        if kind == .only { return "Only when the note taker was the \(part?.name ?? "interviewer or the candidate")." }
        let main =
            switch kind {
            case .whenDiscussed, .only: part == nil ? "Only when discussed." : "Write this only when discussed."
            case .shorter: "Keep this to one or two short lines."
            case .longer: "Go into more detail here."
            case .before(let title): "Put this before \(title.insideASentence)."
            case .after(let title): "Put this after \(title.insideASentence)."
            case .noteShorter: "Keep the whole note short."
            case .noteLonger: "Write detailed notes."
            case .direct: "Be direct and leave out words like maybe and seems."
            case .softer: "Say so when something is a guess."
            case .firstPerson: "Write in the first person."
            }
        guard let part else { return main }
        return "When the note taker was the \(part.name), \(main.prefix(1).lowercased())\(main.dropFirst())"
    }

    private var opposite: Kind? {
        switch kind {
        case .shorter: .longer
        case .longer: .shorter
        case .noteShorter: .noteLonger
        case .noteLonger: .noteShorter
        case .direct: .softer
        case .softer: .direct
        case .before(let title): .after(title)
        case .after(let title): .before(title)
        case .whenDiscussed, .only, .firstPerson: nil
        }
    }

    /// The text with this at the end, in place of anything Goatola added before that says the opposite.
    func added(to text: String) -> String {
        var text = text
        if let opposite { text = text.replacing(Phrase(kind: opposite, part: part).text, with: "") }
        text = text.split(separator: " ").joined(separator: " ")
        guard !isIn(text) else { return text }
        guard !text.isEmpty else { return self.text }
        return text + (text.last?.isPunctuation == true ? " " : ". ") + self.text
    }

    /// Whether the text says this already, for this part or for both.
    func isIn(_ text: String) -> Bool {
        text.contains(self.text) || (part != nil && kind != .only && text.contains(Phrase(kind: kind).text))
    }

    static func all(titles: [String]) -> [Phrase] {
        let kinds: [Kind] =
            [.whenDiscussed, .shorter, .longer, .only, .noteShorter, .noteLonger, .direct, .softer, .firstPerson]
            + titles.flatMap { [.before($0), .after($0)] }
        return kinds.flatMap { kind in
            [nil, .interviewer, .candidate].map { Phrase(kind: kind, part: $0) }
        }
    }

    /// The one a suggested text ends with.
    static func last(in text: String, titles: [String]) -> Phrase? {
        all(titles: titles).filter { text.hasSuffix($0.text) }.max { $0.text.count < $1.text.count }
    }
}

extension MyPart {
    var name: String {
        switch self {
        case .interviewer: "interviewer"
        case .candidate: "candidate"
        }
    }

    var other: MyPart { self == .interviewer ? .candidate : .interviewer }
}

extension String {
    /// Lowers the first letter unless the word is an abbreviation or "I".
    public var insideASentence: String {
        let word = prefix { !$0.isWhitespace }
        guard word != "I", word.dropFirst().allSatisfy({ !$0.isUppercase }) else { return self }
        return prefix(1).lowercased() + dropFirst()
    }
}
