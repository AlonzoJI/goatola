import GoatolaKit
import Testing

@testable import GoatolaTemplates

private let learner = NoteShapeLearner()

private func suggest(
    _ notes: [NotePair], for version: TemplateVersion = template(.interviewer), refused: [TemplateSuggestion] = []
) async throws -> [TemplateSuggestion] {
    try await learner.suggestions(for: version, from: notes, refused: refused)
}

@Suite struct ClearPatterns {
    @Test(arguments: ["Hire signal", "hire signal: yes", "HIRE SIGNAL"])
    func addsAHeadingTypedIntoFourOfSix(_ typed: String) async throws {
        let found = try await suggest(notes(6).changing(4) { $0.typing(typed) })
        let only = try #require(found.first)
        #expect(found.count == 1)
        #expect(only.change.edit == .addSection(TemplateSection(id: "hire-signal", title: "Hire signal"), at: 6))
        #expect(only.meetingIDs == ["m1", "m2", "m3", "m4"])
        #expect(only.change.headline == "You keep adding a hire signal.")
        #expect(only.change.reason == "You typed one into 4 of your last 6 interviewer notes, but the template doesn’t ask for it.")
        #expect(learner.apply(only.change, to: mock).titles.suffix(2) == ["Hire signal", "Next steps"])
    }

    @Test func asksForASectionOnlyWhenDiscussed() async throws {
        let found = try await suggest(notes(6).changing(3) { $0.cutting("Metrics") })
        #expect(found.map(\.change.edit) == [.changeInstructions(sectionID: "metrics", text: "Only when discussed.")])
        let changed = learner.apply(try #require(found.first).change, to: template(.interviewer))
        #expect(try await suggest(notes(6).changing(3) { $0.cutting("Metrics") }, for: changed).isEmpty)
    }

    @Test func dropsASectionThatIsAlwaysCut() async throws {
        let found = try await suggest(notes(4).changing(4) { $0.cutting("Metrics") })
        #expect(found.map(\.change.edit) == [.dropSection(id: "metrics")])
        #expect(found.first?.change.reason == "They were cut from 4 of your last 4 interviewer notes and never kept.")
    }

    @Test func movesASectionOnce() async throws {
        let history = notes(5).changing(3) { $0.moving("Strengths", before: "Product sense") }
        let found = try await suggest(history)
        #expect(found.map(\.change.edit) == [.moveSection(id: "strengths", to: 1)])
        #expect(found.first?.change.reason == "You put them before product sense in 3 of your last 5 interviewer notes.")
        let changed = learner.apply(try #require(found.first).change, to: template(.interviewer))
        #expect(changed.titles.prefix(3) == ["Tell me about yourself", "Strengths", "Product sense"])
        #expect(try await suggest(history, for: changed).isEmpty)
    }

    @Test func learnsTheLengthOfASection() async throws {
        let short = try await suggest(notes(5).changing(3) { $0.rewording(under: "Strategy", to: "Good plan") })
        #expect(short.map(\.change.edit) == [.changeInstructions(sectionID: "strategy", text: "Keep this to one or two short lines.")])
        let long = try await suggest(
            notes(5).changing(3) { $0.rewording(under: "Strategy", to: MadeUpNote.line + " " + MadeUpNote.line) })
        #expect(long.map(\.change.edit) == [.changeInstructions(sectionID: "strategy", text: "Go into more detail here.")])
    }

    @Test func learnsTheLengthOfTheWholeNote() async throws {
        let found = try await suggest(
            notes(5).changing(3) { note in
                ["Product sense", "Strategy", "Metrics", "Strengths"].reduce(note) { $0.rewording(under: $1, to: "Good") }
            })
        #expect(found.map(\.change.edit) == [.changePersona(mock.persona + " Keep the whole note short.")])
    }

    @Test func learnsTone() async throws {
        let hedged = notes(4).map { note in
            var note = note
            note.written.blocks[2].text = "They maybe seemed to know the user and perhaps the problem"
            note.kept = note.written
            return note
        }
        let found = try await suggest(
            hedged.changing(3) { $0.rewording(under: "Product sense", to: "They knew the user and also the problem") })
        #expect(found.map(\.change.edit) == [
            .changePersona(mock.persona + " Be direct and leave out words like maybe and seems.")
        ])
    }

    @Test func onlyTheTenNewestCount() async throws {
        let old = notes(10).map(\.pair) + notes(5, from: 11).changing(5) { $0.typing("Hire signal") }
        #expect(try await suggest(old).isEmpty)
    }
}

@Suite struct WeakAndMixedPatterns {
    @Test func twoOfTenIsNotEnough() async throws {
        #expect(try await suggest(notes(10).changing(2) { $0.typing("Hire signal").cutting("Metrics") }).isEmpty)
    }

    @Test func untouchedNotesTeachNothing() async throws {
        #expect(try await suggest(notes(10).map(\.pair)).isEmpty)
    }

    @Test func oppositeLengthsCancelOut() async throws {
        let mixed =
            notes(3).changing(3) { $0.rewording(under: "Strategy", to: "Good plan") }
            + notes(3, from: 4).changing(3) { $0.rewording(under: "Strategy", to: MadeUpNote.line + " " + MadeUpNote.line) }
        #expect(try await suggest(mixed).isEmpty)
    }

    @Test func oppositeOrdersCancelOut() async throws {
        let other = (4...6).map {
            MadeUpNote("m\($0)", part: .interviewer, headings: ["Product sense", "Strengths", "Strategy", "Metrics"])
                .moving("Strengths", before: "missing").pair
        }
        let mixed = notes(3).changing(3) { $0.moving("Strengths", before: "Strategy") } + other
        #expect(try await suggest(mixed).isEmpty)
    }

    @Test func aRenamedHeadingWasNotCut() async throws {
        #expect(try await suggest(notes(5).changing(4) { $0.renaming("Metrics", to: "Numbers") }).isEmpty)
    }

    @Test func aHeadingTypedInTheMiddleDoesNotLookLikeTrimming() async throws {
        let found = try await suggest(
            notes(5).changing(4) { $0.typing("Hire signal", under: "Strategy") })
        #expect(found.map(\.change.edit) == [.addSection(TemplateSection(id: "hire-signal", title: "Hire signal"), at: 3)])
    }
}

@Suite struct Parts {
    @Test func partsAreNotAddedTogether() async throws {
        let split =
            notes(2).changing(2) { $0.typing("Hire signal") }
            + notes(2, from: 3, part: .candidate).changing(2) { $0.typing("Hire signal") }
        #expect(try await suggest(split, for: mock).isEmpty)
        #expect(try await suggest(split, for: template(.interviewer)).isEmpty)
    }

    @Test func whatOnePartTeachesNamesThatPart() async throws {
        let found = try await suggest(
            notes(4).changing(3) { $0.typing("Hire signal").cutting("Metrics").moving("Strengths", before: "Strategy") }
                + notes(4, from: 5, part: .candidate).map(\.pair),
            for: mock)
        #expect(found.count == 3)
        #expect(found.allSatisfy { $0.change.myPart == .interviewer && !$0.meetingIDs.contains("m5") })
        let changed = found.reduce(mock) { learner.apply($1.change, to: $0) }
        #expect(changed.section(titled: "Hire signal")?.instructions == "Only when the note taker was the interviewer.")
        #expect(changed.section(titled: "Metrics")?.instructions == "When the note taker was the interviewer, write this only when discussed.")
        #expect(changed.section(titled: "Strengths")?.instructions == "When the note taker was the interviewer, put this before strategy.")
        #expect(changed.persona == mock.persona)
    }

    @Test func aHabitInBothPartsIsOneChange() async throws {
        let found = try await suggest(
            notes(3).changing(3) { $0.typing("Hire signal") }
                + notes(3, from: 4, part: .candidate).changing(3) { $0.typing("Hire signal") },
            for: mock)
        #expect(found.count == 1)
        #expect(found.first?.change.myPart == nil)
        #expect(found.first?.meetingIDs.count == 6)
        #expect(found.first?.change.edit == .addSection(TemplateSection(id: "hire-signal", title: "Hire signal"), at: 6))
    }

    @Test func aNoteWithNoAnswerTeachesNothing() async throws {
        let unknown = notes(4, part: nil).changing(4) { $0.typing("Hire signal") }
        #expect(try await suggest(unknown, for: mock).isEmpty)
        #expect(try await suggest(unknown, for: template(.none)).count == 1)
    }
}

@Suite struct Refusing {
    private static let histories: [@Sendable (MadeUpNote) -> MadeUpNote] = [
        { $0.typing("Hire signal") }, { $0.cutting("Metrics") }, { $0.moving("Strengths", before: "Product sense") },
        { $0.rewording(under: "Strategy", to: "Good plan") },
    ]

    @Test(arguments: histories.indices, [TemplatePart.interviewer, .askEachTime])
    func aRefusedChangeStaysAway(_ index: Int, _ part: TemplatePart) async throws {
        let first = try await suggest(notes(5).changing(3, Self.histories[index]), for: template(part))
        #expect(first.count == 1)
        // More notes with the same habit, and a template that has been edited since.
        var later = template(part)
        later.persona = "Someone else."
        for section in later.sections.indices { later.sections[section].instructions = "Say what happened." }
        let more = notes(8).changing(7, Self.histories[index])
        #expect(try await suggest(more, for: later, refused: first).isEmpty)
        #expect(try await suggest(more, for: later).count == 1)
    }

    @Test func aNoFromOnePartLeavesTheOther() async throws {
        let asInterviewer = notes(3).changing(3) { $0.typing("Hire signal") }
        let refused = try await suggest(asInterviewer, for: mock)
        let asCandidate = notes(3, from: 4, part: .candidate).changing(3) { $0.typing("Hire signal") }
        let found = try await suggest(asInterviewer + asCandidate, for: mock, refused: refused)
        #expect(found.map(\.change.myPart) == [.candidate])
        #expect(found.first?.meetingIDs == ["m4", "m5", "m6"])
    }
}

@Suite struct Applying {
    @Test func theSampleSuggestionsWork() {
        let changed = Sample.suggestions.reduce(mock) { learner.apply($1.change, to: $0) }
        #expect(changed.titles == [
            "Tell me about yourself", "Product sense", "Strategy", "Metrics", "Strengths", "Areas to improve", "Hire signal",
            "Next steps",
        ])
        #expect(changed.section(titled: "Metrics")?.instructions == "Only when discussed.")
    }

    @Test func laterTypingStays() {
        var edited = mock
        edited.sections[3].instructions = "What they would measure"
        #expect(
            learner.apply(Sample.suggestions[1].change, to: edited).sections[3].instructions
                == "What they would measure. Only when discussed.")
    }

    @Test func anOldSuggestionNeverBringsBackDeletedText() {
        let old = TemplateChange(
            edit: .changeInstructions(
                sectionID: "strategy", text: "Ask what Priya Shah said about her visa. Put this before metrics."),
            headline: "", reason: "")
        var edited = mock
        // The section the suggestion names has a new title, so its sentence is no longer known.
        edited.sections[3].title = "Numbers"
        edited.sections[2].instructions = ""
        #expect(learner.apply(old, to: edited) == edited)
    }

    @Test func theOppositeIsReplaced() {
        #expect(Phrase(kind: .longer).added(to: "Say why. Keep this to one or two short lines.") == "Say why. Go into more detail here.")
    }

    @Test func aMissingSectionChangesNothing() {
        for edit in [TemplateEdit.dropSection(id: "x"), .moveSection(id: "x", to: 0), .changeInstructions(sectionID: "x", text: "y")] {
            #expect(learner.apply(TemplateChange(edit: edit, headline: "", reason: ""), to: mock) == mock)
        }
    }
}
