import GoatolaKit

/// The last look at anything learned from notes. It knows nothing about how the result was made and fails when a
/// single word could have come from a meeting.
enum ShapeCheck {
    static func passes(_ change: TemplateChange, in template: TemplateVersion) -> Bool {
        switch change.edit {
        case .addSection(let section, _):
            return isStructure(section.title) && isPhrase(section.instructions, titles: template.titles)
        case .dropSection(let id), .moveSection(let id, _): return template.index(of: id) != nil
        case .changeInstructions(let id, let text):
            guard let index = template.index(of: id) else { return false }
            return adds(text, to: template.sections[index].instructions, titles: template.titles)
        case .changePersona(let text): return adds(text, to: template.persona, titles: template.titles)
        }
    }

    static func passes(_ made: TemplateVersion, knownTitles: [String]) -> Bool {
        Personas.all.contains(made.persona)
            && made.sections.allSatisfy { section in
                (knownTitles.contains(section.title) || isStructure(section.title))
                    && isPhrase(section.instructions, titles: [])
            }
    }

    private static func isStructure(_ title: String) -> Bool { StructureWords.title(from: title) == title }

    private static func isPhrase(_ text: String, titles: [String]) -> Bool {
        text.isEmpty || Phrase.all(titles: titles).contains { $0.text == text }
    }

    private static func adds(_ text: String, to current: String, titles: [String]) -> Bool {
        Phrase.all(titles: titles).contains { $0.added(to: current) == text }
    }
}
