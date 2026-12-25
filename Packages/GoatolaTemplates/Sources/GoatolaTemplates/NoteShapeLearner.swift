import Foundation
import GoatolaKit

public enum TemplateLearnerError: Error, Sendable, Hashable {
    /// The picked notes have no headings in common that are safe to use.
    case nothingShared
}

/// Learns from the shape of kept notes, on this Mac and without a model.
///
/// It compares headings, their order, lengths and a few small words such as maybe. The only text it can put in a
/// template is a `Phrase`, or a heading listed in `StructureWords`, and `ShapeCheck` looks at every result again.
public struct NoteShapeLearner: TemplateLearner {
    /// How many notes must show the same edit.
    public static let enough = 3
    /// How many of the newest notes count.
    public static let window = 10

    private let knownTitles: [String]

    /// - Parameter knownTitles: Section titles from Jared's own templates, which are already safe to use in another.
    public init(knownTitles: [String] = []) { self.knownTitles = knownTitles }

    // MARK: Suggestions

    /// Pass the notes newest first. Notes from the two parts never count toward the same total.
    public func suggestions(
        for template: TemplateVersion, from notes: [NotePair], refused: [TemplateSuggestion]
    ) async throws -> [TemplateSuggestion] {
        let refusals = Refusals(refused, for: template)
        let groups = Self.groups(notes, for: template)
        let found = groups.map { group in
            (group.part, Findings(group, template: template, refusals: refusals).all)
        }
        // The same habit in both parts is one change for the whole template.
        var changes: [Finding] = []
        for (part, findings) in found {
            for finding in findings {
                if let same = changes.firstIndex(where: { $0.key == finding.key }) {
                    changes[same] = changes[same].joined(with: finding)
                } else {
                    var finding = finding
                    finding.part = part
                    changes.append(finding)
                }
            }
        }
        return changes
            .sorted { $0.meetingIDs.count > $1.meetingIDs.count }
            .compactMap { finding in
                guard let change = finding.change(in: template), ShapeCheck.passes(change, in: template),
                    apply(change, to: template) != template
                else { return nil }
                return TemplateSuggestion(
                    templateID: template.templateID, change: change, meetingIDs: finding.meetingIDs)
            }
    }

    struct Group {
        var part: MyPart?
        var edits: [NoteEdits]
        /// False when the template is only ever used for one part, so its sentences need not name it.
        var needsPartNamed: Bool
    }

    private static func groups(_ notes: [NotePair], for template: TemplateVersion) -> [Group] {
        func newest(where isIncluded: (NotePair) -> Bool) -> [NoteEdits] {
            notes.lazy.filter(isIncluded).prefix(window).map(NoteEdits.init)
        }
        switch template.myPart {
        case .interviewer:
            return [Group(part: .interviewer, edits: newest { $0.myPart != .candidate }, needsPartNamed: false)]
        case .candidate:
            return [Group(part: .candidate, edits: newest { $0.myPart != .interviewer }, needsPartNamed: false)]
        case .askEachTime:
            // A note with no answer yet could be either, so it teaches nothing.
            return MyPart.allCases.map { part in
                Group(part: part, edits: newest { $0.myPart == part }, needsPartNamed: true)
            }
        case .none: return [Group(part: nil, edits: newest { $0.myPart == nil }, needsPartNamed: false)]
        }
    }

    // MARK: Applying

    public func apply(_ change: TemplateChange, to version: TemplateVersion) -> TemplateVersion {
        var version = version
        switch change.edit {
        case .addSection(let section, let position):
            guard version.section(titled: section.title) == nil else { break }
            version.sections.insert(section, at: min(max(position, 0), version.sections.count))
        case .dropSection(let id): version.sections.removeAll { $0.id == id }
        case .moveSection(let id, let position):
            guard let from = version.index(of: id) else { break }
            let section = version.sections.remove(at: from)
            version.sections.insert(section, at: min(max(position, 0), version.sections.count))
        case .changeInstructions(let id, let text):
            guard let index = version.index(of: id) else { break }
            version.sections[index].instructions = Self.adding(text, to: version.sections[index].instructions, in: version)
        case .changePersona(let text): version.persona = Self.adding(text, to: version.persona, in: version)
        }
        return version
    }

    /// Adds only the new sentence, so anything Jared typed since the suggestion was made stays.
    /// A sentence it no longer knows adds nothing, because the rest of an old suggestion is text Jared may have deleted.
    private static func adding(_ text: String, to current: String, in version: TemplateVersion) -> String {
        Phrase.last(in: text, titles: version.titles)?.added(to: current) ?? current
    }

    // MARK: A new template

    /// Leaves Ask closed while recording, because nothing in a note says whether it was a real interview.
    public func makeTemplate(from notes: [NoteDocument]) async throws -> TemplateVersion {
        let shapes = notes.map(NoteShape.init)
        // A heading from one note out of many is a detail and not a habit.
        let needed = notes.count < 2 ? 1 : max(2, (notes.count + 1) / 2)
        var places: [String: [Double]] = [:]
        for shape in shapes {
            let keys = shape.parts.map(\.key).filter { !$0.isEmpty }
            var seen: Set<String> = []
            for (index, key) in keys.enumerated() where seen.insert(key).inserted {
                places[key, default: []].append(Double(index) / Double(max(1, keys.count - 1)))
            }
        }
        let shared = places.filter { $0.value.count >= needed }
            .compactMap { key, places -> (title: String, place: Double, isEverywhere: Bool)? in
                guard let title = title(for: key, in: notes) else { return nil }
                let place = key == NoteShape.nextSteps ? 2 : places.reduce(0, +) / Double(places.count)
                return (title, place, places.count == notes.count)
            }
            .sorted { ($0.place, $0.title) < ($1.place, $1.title) }
        guard !shared.isEmpty else { throw TemplateLearnerError.nothingShared }
        let version = TemplateVersion(
            templateID: UUID().uuidString, persona: Self.persona(for: notes), myPart: .none,
            sections: shared.map {
                TemplateSection(
                    id: StructureWords.key($0.title).replacing(" ", with: "-"), title: $0.title,
                    instructions: $0.isEverywhere ? "" : Phrase(kind: .whenDiscussed).text)
            },
            askLive: false, createdAt: .now)
        guard ShapeCheck.passes(version, knownTitles: knownTitles) else { throw TemplateLearnerError.nothingShared }
        return version
    }

    private func title(for key: String, in notes: [NoteDocument]) -> String? {
        if let known = knownTitles.first(where: { StructureWords.key($0) == key }) { return known }
        if key == NoteShape.nextSteps { return "Next steps" }
        return notes.lazy.flatMap(\.blocks)
            .compactMap { block in StructureWords.title(from: String(block.text.prefix { $0 != ":" })) }
            .first { StructureWords.key($0) == key }
    }

    private static func persona(for notes: [NoteDocument]) -> String {
        let lengths = notes.map { $0.blocks.map(\.text.wordCount).reduce(0, +) }.sorted()
        let isShort = lengths[lengths.count / 2] < 200
        let scales = notes.compactMap { note in
            Personas.scales.first { scale in
                note.blocks.contains { $0.text.contains(scale.pattern) }
            }
        }
        let scale = scales.count * 2 >= notes.count ? scales.first : nil
        return Personas.text(isShort: isShort, top: scale?.top)
    }
}

/// The only ways a new template can start.
enum Personas {
    struct Scale {
        var top: Int
        var pattern: Regex<Substring>
    }

    /// Scores such as 3/4 or "3 out of 4".
    static var scales: [Scale] {
        [
            Scale(top: 4, pattern: /\b[1-4](?:\.\d)?\s?(?:\/|out of)\s?4\b/),
            Scale(top: 5, pattern: /\b[1-5](?:\.\d)?\s?(?:\/|out of)\s?5\b/),
            Scale(top: 10, pattern: /\b\d0?(?:\.\d)?\s?(?:\/|out of)\s?10\b/),
        ]
    }

    static func text(isShort: Bool, top: Int?) -> String {
        "Someone who writes \(isShort ? "short, plain" : "detailed") notes."
            + (top.map { " Score each part from 1 to \($0)." } ?? "")
    }

    static var all: Set<String> {
        Set([true, false].flatMap { isShort in [nil, 4, 5, 10].map { text(isShort: isShort, top: $0) } })
    }
}
