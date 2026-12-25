import Foundation
import GoatolaKit
import Testing

@testable import GoatolaAsk

private let misheard = Sample.live.segments.first { $0.id == Sample.misheardSegmentID }!

private func fixes(_ list: (Int, String, String)...) -> FakeAPI.Answer {
    Reply.structured(
        .openAI, ["fixes": list.map { ["line": $0.0, "heard": $0.1, "suggested": $0.2] as [String: Any] }])
}

@Suite struct Suggesting {
    @Test func listsWhatWasMisheardInReadingOrder() async throws {
        let api = FakeAPI(fixes((1, "rice", "RICE"), (1, "supper lee", "Supperly"), (1, "wick two", "week two")))
        let found = try await ModelTranscriptCorrector(model: api.model(.openAI)).suggest(for: [misheard], context: .init())
        #expect(found.map(\.heard) == ["supper lee", "wick two", "rice"])
        #expect(found.map(\.suggested) == ["Supperly", "week two", "RICE"])
    }

    @Test func dropsFixesThatChangeTheMeaning() async throws {
        let line = Segment(
            id: 1, meetingID: "m", source: .system, startMs: 0, endMs: 1,
            text: "We can ship in five weeks and revenue grew because parents love it")
        let api = FakeAPI(
            fixes(
                (1, "can", "can't"), (1, "five", "nine"), (1, "revenue", "costs"), (1, "missing words", "missing birds"),
                (2, "love", "dove"), (1, "grew", "grew")))
        let found = try await ModelTranscriptCorrector(model: api.model(.openAI)).suggest(for: [line], context: .init())
        #expect(found.isEmpty)
    }

    @Test func namesThatSoundAlikeAreFixes() {
        #expect(Wording.isMishearing("shiv on", "Siobhan"))
        #expect(Wording.isMishearing("cooper netties", "Kubernetes"))
        #expect(Wording.isMishearing("wick two", "week two"))
        #expect(!Wording.isMishearing("Tuesday", "Friday"))
    }

    @Test(arguments: [
        ("Sam", "Dana"), ("Priya", "Ben"), ("Google", "Kickoff"), ("agree", "disagree"), ("illegal", "legal"),
        ("first", "third"), ("fifteenth", "fiftieth"), ("not good but cheap", "good but not cheap"),
    ])
    func soundingALittleAlikeIsNotEnough(heard: String, suggested: String) {
        #expect(!Wording.isMishearing(heard, suggested))
    }

    @Test func swappingNamesIsNoticed() {
        #expect(Wording.swapsNames("Shivon", "Siobhan"))
        #expect(!Wording.swapsNames("supper lee", "Supperly"))
        #expect(!Wording.swapsNames("Rice", "RICE"))
        #expect(!Wording.swapsNames("Wick two", "week two"))
    }

    @Test func checksTheWordListFirst() async throws {
        let context = CorrectionContext(wordList: [WordFix(heard: "Supper Lee", correct: "Supperly")])
        let api = FakeAPI(fixes((1, "supper lee", "Supper Leigh"), (1, "rice", "RICE")))
        let found = try await ModelTranscriptCorrector(model: api.model(.openAI)).suggest(for: [misheard], context: context)
        #expect(found.map(\.suggested) == ["Supperly", "RICE"])

        // The list still works with no network.
        let offline = ModelTranscriptCorrector(model: FakeAPI(.failure(.notConnectedToInternet)).model(.openAI))
        #expect(try await offline.suggest(for: [misheard], context: context).map(\.suggested) == ["Supperly"])
        let empty = ModelTranscriptCorrector(model: FakeAPI(.failure(.notConnectedToInternet)).model(.openAI))
        await #expect(throws: NoteWriterError.offline) { _ = try await empty.suggest(for: [misheard], context: .init()) }
    }
}

@Suite struct Editing {
    let corrector = ModelTranscriptCorrector(model: nil)

    @Test func matchesWholeWordsAndKeepsSentenceCapitals() {
        #expect(Wording.fix("Rice, price and rice.", [("rice", "RICE")]) == "RICE, price and RICE.")
        #expect(Wording.fix("Wick two or wick two", [("wick two", "week two")]) == "Week two or week two")
        // One pass, so a fix never feeds another.
        #expect(Wording.fix("a b", [("a", "b"), ("b", "a")]) == "b a")
    }

    @Test func onlyHereLeavesOtherLines() {
        var segments = Sample.live.segments
        segments[0].text = "I like rice"
        let fix = Correction(segmentID: Sample.misheardSegmentID, heard: "rice", suggested: "RICE")
        #expect(corrector.edits(for: [fix], scope: .onlyHere, in: segments).map(\.segmentID) == [Sample.misheardSegmentID])
        #expect(corrector.edits(for: [fix], scope: .everywhere, in: segments).count == 2)
    }
}
