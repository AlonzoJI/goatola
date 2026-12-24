import Foundation
import GoatolaKit
import Testing

@testable import GoatolaAudio

private let hourFolder = ProcessInfo.processInfo.environment["GOATOLA_HOUR"].map { URL(filePath: $0) }

/// Checks a one hour meeting for gaps. It takes minutes, so `make check` skips it. To run it:
/// `GOATOLA_HOUR=/some/new/folder swift test --package-path Packages/GoatolaAudio --filter HourTests`
/// The audio stays in that folder, for `Tool/goatola-audio transcribe`.
@Suite(.enabled(if: hourFolder != nil)) struct HourTests {
    private static let openings = [
        "The committee met on Monday and", "After the last review", "Before we order anything",
        "Because the budget is small", "If nobody objects", "When the students come back",
        "According to the survey", "Even with the extra money", "Once the contract is signed",
        "During the summer break",
    ]
    private static let middles = [
        "we decided to paint the hallway green", "the kitchen needs a bigger refrigerator",
        "everyone wants a shorter meeting", "our printer should be replaced", "the garden will get new benches",
        "somebody has to water the plants", "the library can lend us projectors",
        "a volunteer could drive the van", "the website needs clearer pictures",
        "the band asked for more microphones", "the bakery offered free sandwiches",
    ]

    private struct Line {
        var source: AudioSource
        var text: String
        var start: Double
        var end: Double
    }

    @Test func nothingIsMissing() async throws {
        let folder = try #require(hourFolder)
        var meeting = SpokenMeeting(seconds: 3_600)
        var lines: [Line] = []
        var clock = 3.0
        while clock < 3_580 {
            // Nobody speaks for ten minutes in the middle.
            if (1_500..<2_100).contains(clock) { clock = 2_100 }
            let number = lines.count
            let source: AudioSource = number % 5 < 3 ? .system : .mic
            let text = "\(Self.openings[number % 10]) \(Self.middles[(number + number / 10) % 11])."
            let end = try meeting.say(text, source, at: clock)
            lines.append(Line(source: source, text: text, start: clock, end: end))
            // In three of ten lines the other person starts before the turn is over.
            clock = [2, 4, 7].contains(number % 10) ? end - 1.5 : end + [0.3, 1.1, 2.5, 0.6][number % 4]
        }
        // Speakers for the first half, headphones for the second.
        meeting.addEcho(to: 1_800)
        _ = try meeting.save(in: folder)

        let engine = try await SpeechModels.shared.engine()
        var heard: [HeardSegment] = []
        var transcriber = Transcriber(reader: try RecordingReader(folder: folder), engine: engine) { heard.append($0) }
        try await transcriber.run()

        var expected = 0
        var found = 0
        for line in lines {
            let near = heard.filter {
                $0.source == line.source && Double($0.startMs) < line.end * 1_000 + 500
                    && Double($0.endMs) > line.start * 1_000 - 500
            }
            let words = Set(near.flatMap { plainWords($0.text) })
            let wanted = plainWords(line.text)
            let hits = wanted.count { words.contains($0) }
            expected += wanted.count
            found += hits
            if hits < wanted.count {
                print("\(line.source) at \(Int(line.start)) s: \(hits) of \(wanted.count) words. \(line.text)")
                print("   heard: \(near.map(\.text))")
            }
            #expect(hits * 2 > wanted.count, "A gap at \(line.start) seconds")
        }
        let total = heard.reduce(0) { $0 + plainWords($1.text).count }
        print("\(lines.count) lines, \(found) of \(expected) words found, \(total) words written")
        #expect(Double(found) > 0.97 * Double(expected))
        #expect(Double(total) < 1.03 * Double(expected))
        #expect(!heard.contains { (1_515_000..<2_095_000).contains($0.startMs) })
        #expect(heard.allSatisfy { $0.isFinal && $0.startMs < $0.endMs && $0.endMs <= 3_600_000 })
    }
}

func plainWords(_ text: String) -> [String] {
    text.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
}
