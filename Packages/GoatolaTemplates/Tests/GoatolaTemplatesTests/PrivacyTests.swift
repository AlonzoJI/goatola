import Foundation
import GoatolaKit
import Testing

@testable import GoatolaTemplates

private let learner = NoteShapeLearner()

/// Names, quotes, numbers and details, each typed as a heading in every note.
private let secrets = [
    "Sam Rivera", "Priya", "Notes on Sam", "Sam's strengths", "Sam’s score", "Feedback for Jordan Lee", "Will", "Grace",
    "Mark", "Hope", "Acme", "Acme pricing", "Busy parents", "Supperly", "Goldman interview", "Score 3", "3/4", "“I froze”",
    "She cried", "Salary", "sam@example.com", "614-555-0100", "No hire", "Strong hire", "Fired in March", "Zoë questions",
    "李雷", "Hire signal for Dana", "https://example.com", "Visa status", "Pregnant",
]

/// Every word a person could read in what was learned.
private func words(in change: TemplateChange) -> String {
    let edit =
        switch change.edit {
        case .addSection(let section, _): "\(section.id) \(section.title) \(section.instructions)"
        case .dropSection(let id): id
        case .moveSection(let id, _): id
        case .changeInstructions(let id, let text): "\(id) \(text)"
        case .changePersona(let text): text
        }
    return [edit, change.headline, change.reason].joined(separator: " ")
}

@Suite struct Privacy {
    @Test(arguments: secrets)
    func aSecretInEveryNoteIsNeverLearned(_ secret: String) async throws {
        let history = notes(10).changing(10) { note in
            note.typing(secret).typing("\(secret): went well").renaming("Strategy", to: secret)
                .rewording(under: "Metrics", to: secret)
        }
        let found = try await learner.suggestions(for: template(.interviewer), from: history, refused: [])
        // Something is still learned, from the shape alone.
        #expect(!found.isEmpty)
        for suggestion in found {
            #expect(!words(in: suggestion.change).contains(secret))
            if case .addSection = suggestion.change.edit { Issue.record("Learned \(suggestion.change.edit)") }
        }
    }

    @Test func aNameBesideARealHeadingStaysBehind() async throws {
        let names = ["Sam Rivera", "Priya Shah", "Jordan Lee", "Dana Kim", "Alex Chen"]
        let history = zip(notes(5), names).map { note, name in
            note.typing("Hire signal: \(name) is a yes").typing("\(name)").typing("“\(name) said so”").pair
        }
        let found = try await learner.suggestions(for: template(.interviewer), from: history, refused: [])
        #expect(found.map(\.change.edit).contains(.addSection(TemplateSection(id: "hire-signal", title: "Hire signal"), at: 6)))
        for name in names.flatMap({ $0.split(separator: " ") }) {
            #expect(!found.contains { words(in: $0.change).contains(name) })
        }
    }

    @Test func aNewTemplateHoldsNoNames() async throws {
        let documents = secrets.prefix(6).map { _ in
            var note = MadeUpNote("m", headings: ["Strengths", "Areas to improve"] + secrets)
            note.kept.summary = "Sam Rivera did well."
            return note.kept
        }
        let made = try await learner.makeTemplate(from: Array(documents))
        #expect(made.titles == ["Strengths", "Areas to improve", "Next steps"])
        #expect(made.sections.allSatisfy { $0.instructions.isEmpty })
        // Only that notes are scored out of 4, and never what a score was.
        #expect(made.persona == "Someone who writes detailed notes. Score each part from 1 to 4.")
    }

    /// The check must catch a leak by itself, whatever let it through.
    @Test func theCheckRefusesAnythingItDoesNotKnow() {
        func passes(_ edit: TemplateEdit) -> Bool {
            ShapeCheck.passes(TemplateChange(edit: edit, headline: "", reason: ""), in: mock)
        }
        for secret in secrets {
            #expect(!passes(.addSection(TemplateSection(title: secret), at: 0)))
            #expect(!passes(.addSection(TemplateSection(title: "Strengths", instructions: secret), at: 0)))
            #expect(!passes(.changeInstructions(sectionID: "metrics", text: "Only when discussed. \(secret)")))
            #expect(!passes(.changePersona(mock.persona + " " + secret)))
            #expect(!passes(.changePersona(secret)))
            var made = mock
            made.sections = [TemplateSection(title: secret)]
            made.persona = "Someone who writes detailed notes."
            #expect(!ShapeCheck.passes(made, knownTitles: []))
            made.sections = [TemplateSection(title: "Strengths")]
            #expect(ShapeCheck.passes(made, knownTitles: []))
            made.persona += secret
            #expect(!ShapeCheck.passes(made, knownTitles: []))
        }
        #expect(passes(.changePersona(mock.persona + " Write in the first person.")))
    }

    @Test(arguments: [
        "Do not hire", "Not a fit", "Gap interview", "Candidate did not know the answer", "Reasons they are not a fit",
        "Offer from Gap", "Signal interview", "Did not improve", "Why they are not a fit",
    ])
    func harmlessWordsCannotAddUpToAVerdict(_ heading: String) async throws {
        #expect(StructureWords.title(from: heading) == nil)
        let history = notes(10).changing(10) { $0.typing(heading).typing("\(heading): froze") }
        let found = try await learner.suggestions(for: template(.interviewer), from: history, refused: [])
        #expect(!found.contains { if case .addSection = $0.change.edit { true } else { false } })
        // One note is the easiest way in, because nothing has to be shared.
        let single = MadeUpNote("m", headings: ["Strengths", heading]).kept
        #expect(try await learner.makeTemplate(from: [single]).titles == ["Strengths", "Next steps"])
    }

    @Test func noListedHeadingHoldsAFirstNameOrAVerdict() {
        let words = """
            will mark may grace hope faith joy art bill rich frank dawn june april august summer autumn rose lily ivy daisy
            jack john james mary sam alex jordan taylor morgan chase drew sky robin dean guy pat sue rob nick gene ray victor
            miles chance reed wade cliff glen heath brook sandy penny ruby pearl amber crystal destiny charity patience
            not no never reject rejected strong weak failed passed yes
            """.split(whereSeparator: \.isWhitespace).map(String.init)
        let used = Set(StructureWords.headings.flatMap { $0.lowercased().split(separator: " ").map(String.init) })
        #expect(used.isDisjoint(with: words))
        for heading in StructureWords.headings { #expect(StructureWords.title(from: heading) != nil) }
    }

    @Test func theStartingTemplatesUseListedHeadings() {
        for title in Sample.templateVersions.flatMap(\.titles) { #expect(StructureWords.title(from: title) == title) }
    }
}

@Suite struct MakingOne {
    @Test func keepsWhatMostNotesShare() async throws {
        let headings = [
            ["Strengths", "Areas to improve", "Hire signal"], ["Strengths", "Areas to improve", "Pricing"],
            ["Strengths", "Hire signal", "Areas to improve"], ["Areas to improve"],
        ]
        let made = try await learner.makeTemplate(
            from: headings.map { titles in
                var note = MadeUpNote("m", headings: titles)
                note.kept.blocks[2].text = "Clear answer, 3/4"
                return note.kept
            })
        #expect(made.titles == ["Strengths", "Areas to improve", "Hire signal", "Next steps"])
        #expect(made.sections.map(\.instructions) == ["Only when discussed.", "", "Only when discussed.", ""])
        #expect(made.persona == "Someone who writes short, plain notes. Score each part from 1 to 4.")
        #expect(!made.askLive)
        #expect(made.version == 1)
    }

    @Test func usesTitlesJaredAlreadyChose() async throws {
        let note = MadeUpNote("m", headings: ["Casing drills"]).kept
        #expect(try await learner.makeTemplate(from: [note, note]).titles == ["Next steps"])
        #expect(try await NoteShapeLearner(knownTitles: ["Casing drills"]).makeTemplate(from: [note, note]).titles == ["Casing drills", "Next steps"])
    }

    @Test func saysSoWhenNothingIsShared() async throws {
        let notes = ["Sam", "Priya"].map { NoteDocument(summary: "", blocks: [NoteBlock(author: .user, kind: .heading, text: $0)]) }
        await #expect(throws: TemplateLearnerError.nothingShared) { try await learner.makeTemplate(from: notes) }
        await #expect(throws: TemplateLearnerError.nothingShared) { try await learner.makeTemplate(from: []) }
    }
}
