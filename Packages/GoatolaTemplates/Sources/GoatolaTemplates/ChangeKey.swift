import GoatolaKit

/// What a change is about, however it is worded. Tells whether a suggestion was already refused.
enum ChangeKey: Hashable {
    case add(String)
    case cut(sectionID: String)
    case order(Set<SectionPair>)
    case say(Phrase.Kind, sectionID: String?)
    /// Written by something other than this learner.
    case other(TemplateEdit)
}

struct SectionPair: Hashable {
    /// The IDs in the order they should be in.
    var first: String
    var second: String
}

extension TemplateVersion {
    var titles: [String] { sections.map(\.title) }

    func index(of sectionID: String) -> Int? { sections.firstIndex { $0.id == sectionID } }

    func section(titled title: String) -> TemplateSection? {
        let key = StructureWords.key(title)
        return sections.first { StructureWords.key($0.title) == key }
    }

    var nextStepsIndex: Int? { sections.firstIndex { StructureWords.key($0.title) == NoteShape.nextSteps } }

    /// The pairs that change sides when a section moves.
    func pairs(moving sectionID: String, to position: Int) -> Set<SectionPair> {
        guard let from = index(of: sectionID) else { return [] }
        let to = min(max(position, 0), sections.count - 1)
        if to < from { return Set(sections[to..<from].map { SectionPair(first: sectionID, second: $0.id) }) }
        return Set(sections[from...to].dropFirst().map { SectionPair(first: $0.id, second: sectionID) })
    }

    /// The pairs an instruction such as "Put this before metrics" already covers.
    func pairs(from phrase: Phrase, in sectionID: String) -> Set<SectionPair> {
        switch phrase.kind {
        case .before(let title), .after(let title):
            guard let target = section(titled: title).flatMap({ index(of: $0.id) }) else { return [] }
            return pairs(moving: sectionID, to: target)
        default: return []
        }
    }

    func key(of change: TemplateChange) -> ChangeKey {
        switch change.edit {
        case .addSection(let section, _): return .add(StructureWords.key(section.title))
        case .dropSection(let id): return .cut(sectionID: id)
        case .moveSection(let id, let position): return .order(pairs(moving: id, to: position))
        case .changeInstructions(let id, let text):
            guard let phrase = Phrase.last(in: text, titles: titles) else { return .other(change.edit) }
            switch phrase.kind {
            case .whenDiscussed, .only: return .cut(sectionID: id)
            case .before, .after: return .order(pairs(from: phrase, in: id))
            default: return .say(phrase.kind, sectionID: id)
            }
        case .changePersona(let text):
            guard let phrase = Phrase.last(in: text, titles: titles) else { return .other(change.edit) }
            return .say(phrase.kind, sectionID: nil)
        }
    }
}

/// What Jared has said no to.
struct Refusals {
    private let refused: [(key: ChangeKey, part: MyPart?)]

    init(_ suggestions: [TemplateSuggestion], for version: TemplateVersion) {
        refused = suggestions.map { (version.key(of: $0.change), $0.change.myPart) }
    }

    /// A no that covered both parts covers each of them.
    private func applies(_ part: MyPart?, to other: MyPart?) -> Bool { part == nil || other == nil || part == other }

    func covers(_ key: ChangeKey, for part: MyPart?) -> Bool {
        refused.contains { $0.key == key && applies($0.part, to: part) }
    }

    /// Moving one section up or its neighbor down is the same change.
    func pairs(for part: MyPart?) -> Set<SectionPair> {
        refused.reduce(into: []) { pairs, refusal in
            if case .order(let more) = refusal.key, applies(refusal.part, to: part) { pairs.formUnion(more) }
        }
    }
}
