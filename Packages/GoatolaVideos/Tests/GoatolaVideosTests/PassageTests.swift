import Foundation
import GoatolaKit
import Testing

@testable import GoatolaVideos

@Suite struct CaptionTextTests {
    @Test func decodesTwiceAndJoinsLines() {
        #expect(CaptionText.clean("you&amp;#39;re  here\nnow &amp;quot;Yeah.&amp;quot;") == "you're here now \"Yeah.\"")
        #expect(CaptionText.clean("you&#39;re") == "you're")
        #expect(CaptionText.clean(" [\u{266a}] &#9834; &#x266A; ") == "[\u{266a}] \u{266a} \u{266a}")
    }

    @Test func decodesOneLayerAtATimeAndLeavesTheUnknown() {
        #expect(CaptionText.decoded("&amp;#39;") == "&#39;")
        #expect(CaptionText.decoded("&bogus; &#0; &#x110000; & alone") == "&bogus; &#0; &#x110000; & alone")
    }
}

@Suite struct PassageTests {
    private func lines(_ texts: [String], every ms: Int = 3_000) -> [CaptionLine] {
        texts.enumerated().map { CaptionLine(startMs: $0 * ms, endMs: ($0 + 1) * ms, text: $1) }
    }

    @Test func aRealTranscriptKeepsEveryWordInOrder() throws {
        let real = YouTubeFetcher.lines(in: Fixture.xml(Fixture.real.segments + Fixture.real.quoteSegments))
        let passages = Passages.join(real)
        let expected = (Fixture.real.segments + Fixture.real.quoteSegments).flatMap { words(CaptionText.decoded($0.text)) }
        #expect(passages.flatMap { words($0.text) } == expected)
        #expect(passages.first?.startMs == 12_645)
        #expect(passages.allSatisfy { $0.endMs - $0.startMs <= 25_000 })
        for (one, next) in zip(passages, passages.dropFirst()) { #expect(one.endMs <= next.startMs) }
    }

    @Test func breaksAtTheEndOfASentence() {
        let passages = Passages.join(lines(["one", "two", "three", "four", "five", "six \u{201C}done.\u{201D}", "seven", "eight"]))
        #expect(passages.map(\.text) == ["one two three four five six \u{201C}done.\u{201D}", "seven eight"])
        #expect(passages.map(\.startMs) == [0, 18_000])
    }

    @Test func goesBackToASentenceWhenTheNextOneIsTooLong() {
        let passages = Passages.join(lines(["a", "b", "c", "d."] + Array(repeating: "e", count: 8)))
        #expect(passages.first?.text == "a b c d.")
    }

    @Test func automaticCaptionsWithNoSentencesStillBreak() {
        // Each of these stays up while the next one shows.
        let said = (0..<200).map { CaptionLine(startMs: $0 * 2_000, endMs: $0 * 2_000 + 4_500, text: "word\($0)") }
        let passages = Passages.join(said)
        #expect(passages.flatMap { words($0.text) }.count == 200)
        #expect(passages.dropLast().allSatisfy { (15_000...25_000).contains($0.endMs - $0.startMs) })
    }

    @Test func aLongPauseStartsANewPassage() {
        let passages = Passages.join([
            CaptionLine(startMs: 0, endMs: 2_000, text: "before"), CaptionLine(startMs: 90_000, endMs: 92_000, text: "after"),
        ])
        #expect(passages.map(\.text) == ["before", "after"])
        #expect(passages.map(\.endMs) == [2_000, 92_000])
    }

    @Test func nothingGivesNothing() { #expect(Passages.join([]).isEmpty) }
}

@Suite struct PastedTests {
    @Test func readsTimesOnTheirOwnLine() {
        let lines = PastedTranscript.lines(in: "0:12\nSo in college,\r\n1:15\nI was a\ngovernment major\n1:02:05\nand done")
        #expect(lines.map(\.startMs) == [12_000, 75_000, 3_725_000])
        #expect(lines.map(\.endMs).prefix(2) == [75_000, 3_725_000])
        #expect(lines.map(\.text) == ["So in college,", "I was a government major", "and done"])
    }

    @Test func readsTimesInFrontOfTheWords() {
        let lines = PastedTranscript.lines(in: "[0:12] So in college,\n1:15 I was a\ngovernment major\n 1:02:05   and done")
        #expect(lines.map(\.startMs) == [12_000, 75_000, 3_725_000])
        #expect(lines.map(\.text) == ["So in college,", "I was a government major", "and done"])
    }

    @Test func aTimeThatWasSaidIsNotATime() {
        #expect(PastedTranscript.lines(in: "3:00\nwe met at\n3:04\n2:30 on Monday").map(\.text) == ["we met at", "2:30 on Monday"])
        #expect(PastedTranscript.lines(in: "3:00 we met at\n2:30 on Monday").map(\.text) == ["we met at 2:30 on Monday"])
        #expect(PastedTranscript.lines(in: "0:05\nit was\n1:75\nto one").map(\.text) == ["it was 1:75 to one"])
    }

    @Test func leavesOutTheTimeWrittenInWords() {
        let lines = PastedTranscript.lines(in: "0:01\n1 second\nhello\n1:15\n1 minute, 15 seconds\n15 seconds left")
        #expect(lines.map(\.text) == ["hello", "15 seconds left"])
    }

    @Test func wordsBeforeTheFirstTimeAreKept() {
        #expect(PastedTranscript.lines(in: "Intro\n0:05\nhello").map(\.text) == ["Intro hello"])
    }

    @Test(arguments: ["", "  \n ", "no times in here\nat all", "0:12\n0:15"])
    func givesNothingWithoutTimesAndWords(text: String) { #expect(PastedTranscript.passages(in: text).isEmpty) }

    @Test func keepsEveryWordOfARealOne() {
        let real = YouTubeFetcher.lines(in: Fixture.xml(Fixture.real.segments))
        func clock(_ ms: Int) -> String { "\(ms / 60_000):" + String(format: "%02d", ms / 1_000 % 60) }
        for separator in ["\n", " "] {
            let pasted = real.map { clock($0.startMs) + separator + $0.text }.joined(separator: "\n")
            #expect(PastedTranscript.passages(in: pasted).flatMap { words($0.text) } == real.flatMap { words($0.text) })
        }
    }
}
