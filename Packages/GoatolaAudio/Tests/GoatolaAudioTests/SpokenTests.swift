import Foundation
import GoatolaKit
import Testing

@testable import GoatolaAudio

/// Runs the real models on speech from the `say` command. Skipped until the speech model is on this Mac, which
/// takes one `Tool/goatola-audio model`.
@Suite(.serialized, .enabled("The speech model is not on this Mac") { await SpeechModels.shared.isReady })
struct SpokenTests {
    private func transcript(_ meeting: SpokenMeeting) async throws -> [HeardSegment] {
        let folder = try meeting.save()
        defer { try? FileManager.default.removeItem(at: folder) }
        var heard: [HeardSegment] = []
        let engine = try await SpeechModels.shared.engine()
        var transcriber = Transcriber(reader: try RecordingReader(folder: folder), engine: engine) { heard.append($0) }
        try await transcriber.run()
        return heard
    }

    private func words(_ heard: [HeardSegment], _ source: AudioSource) -> [String] {
        heard.filter { $0.source == source }.flatMap { plainWords($0.text) }
    }

    /// Both people talk, sometimes at once.
    private func conversation() throws -> SpokenMeeting {
        var meeting = SpokenMeeting(seconds: 36)
        try meeting.say("Good morning. Today I want to talk about the budget for the spring festival.", .system, at: 2)
        try meeting.say("Sure. I think we should spend less on posters and more on food.", .mic, at: 9)
        try meeting.say(
            "The gym is free on Saturday, and the library closes too early, so I am leaning toward the gym "
                + "unless anyone knows a reason why it would not work.", .system, at: 20)
        try meeting.say("Wait, the floor is being replaced that week.", .mic, at: 23)
        return meeting
    }

    private static let mine = plainWords(
        "Sure. I think we should spend less on posters and more on food. Wait, the floor is being replaced that week.")

    @Test func peopleTalkingOverEachOtherOnHeadphones() async throws {
        let heard = try await transcript(conversation())
        #expect(words(heard, .mic) == Self.mine)
        let them = words(heard, .system)
        #expect(them.starts(with: ["good", "morning", "today"]))
        #expect(them.suffix(4) == ["it", "would", "not", "work"])
        let reply = try #require(heard.first { $0.source == .mic })
        #expect((8_000...9_500).contains(reply.startMs))
        #expect((0.01...1).contains(reply.rms ?? 0))
    }

    @Test func theCallIsNotMineOnSpeakers() async throws {
        var meeting = try conversation()
        meeting.addEcho()
        // Without the echo taken out, the model does write the other person's words as mine.
        let folder = try meeting.save()
        let reader = try RecordingReader(folder: folder)
        let raw = try await SpeechModels.shared.engine().words(in: reader.samples(.mic, from: 0, count: 8 * 16_000))
        #expect(raw.contains { plainWords($0.text) == ["budget"] })

        #expect(words(try await transcript(meeting), .mic) == Self.mine)
    }

    /// Nobody stops for breath here. Cut without any overlap, "captain an army" came out as "captainan" and "army".
    private static let breathless = [
        "I know Laura will email our lawyer in Rome or captain our marina manager may arrive in "
            + "early January or her mother may remember all nine layers or reactor you will wear your "
            + "yellow woolen mitten or we are willing to allow new members or backpack no one we know "
            + "ever owned a new lemon farm or a warm rainy morning ruined our lawn or napkin an army of "
            + "worms and vermin ran along our wall or I know Laura will email our lawyer in Rome or "
            + "teapot",
        "a warm rainy morning ruined our lawn or popcorn you will wear your yellow woolen mitten "
            + "or I know Laura will email our lawyer in Rome or hiccup no one we know ever owned a new "
            + "lemon farm or her mother may remember all nine layers or outpost an army of worms and "
            + "vermin ran along our wall or we are willing to allow new members or captain our marina "
            + "manager may arrive in early January or a warm rainy morning ruined our lawn or reactor",
        "we are willing to allow new members or hiccup you will wear your yellow woolen mitten or "
            + "her mother may remember all nine layers or outpost our marina manager may arrive in "
            + "early January or I know Laura will email our lawyer in Rome or captain an army of worms "
            + "and vermin ran along our wall or a warm rainy morning ruined our lawn or reactor no one "
            + "we know ever owned a new lemon farm or we are willing to allow new members or backpack",
    ]

    @Test(arguments: breathless) func longSpeechKeepsTheWordsWhereItIsSplit(text: String) async throws {
        var meeting = SpokenMeeting(seconds: 26)
        try meeting.say(text, .mic, at: 1)
        let heard = try await transcript(meeting)
        #expect(heard.count > 1)
        let changes = words(heard, .mic).difference(from: plainWords(text))
        #expect(changes.isEmpty, "\(changes.map { "\($0)" }) in \(heard.map(\.text))")
    }

    @Test func aQuietRoomIsNeverSentToTheModel() async throws {
        #expect(try await transcript(SpokenMeeting(seconds: 60)).isEmpty)
    }
}
