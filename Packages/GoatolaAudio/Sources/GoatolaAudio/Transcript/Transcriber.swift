import Foundation
import GoatolaKit

/// Turns the files of one recording into segments, from the start.
struct Transcriber {
    /// How far the recording has got.
    struct Progress: Equatable {
        /// Samples that are safe to read.
        var ready: Int
        var isComplete: Bool
    }

    /// New speech between two drafts. About a second.
    private static let draftEvery = 4 * Speech.block
    /// Further behind than this, only finished words are worth the work.
    private static let late = 8 * Speech.block

    private struct Lane {
        var source: AudioSource
        var finder: SpeechFinder
        /// Length of the speech at the last draft.
        var drafted = 0
        var showsDraft = false
        /// Set after a split, until the speech ends.
        var seam: Seam?
    }

    private let reader: RecordingReader
    private let engine: any SpeechEngine
    private let send: (HeardSegment) -> Void
    private var lanes: [Lane]
    private var echo: EchoRemover?

    init(reader: RecordingReader, engine: any SpeechEngine, send: @escaping (HeardSegment) -> Void) {
        self.reader = reader
        self.engine = engine
        self.send = send
        lanes = reader.sources.map { Lane(source: $0, finder: SpeechFinder { engine.makeVoiceDetector() }) }
        // With one track there is no call to take out.
        echo = reader.sources.count == 2 ? EchoRemover(engine: engine) : nil
    }

    /// A recording that is already complete.
    mutating func run() async throws {
        let whole = Progress(ready: reader.length, isComplete: true)
        try await run(drafts: false) { whole }
    }

    /// - Parameter progress: Called again after a short wait whenever everything ready has been read.
    mutating func run(drafts: Bool, progress: () async -> Progress) async throws {
        var place = 0
        while true {
            try Task.checkCancellation()
            let now = await progress()
            let wanted = now.isComplete ? 1 : Speech.block
            guard now.ready - place >= wanted else {
                if now.isComplete { break }
                try await Task.sleep(for: .milliseconds(200))
                continue
            }
            let isLate = now.ready - place > Self.late
            try await read(at: place, drafts: drafts && !now.isComplete && !isLate)
            place += Speech.block
        }
        for index in lanes.indices {
            var found: [SpeechFinder.Found] = []
            if lanes[index].source == .mic, let rest = try await echo?.finish() {
                found = try await lanes[index].finder.add(rest)
            }
            found += try await lanes[index].finder.finish()
            try await handle(found, lane: index, drafts: false)
        }
    }

    private mutating func read(at place: Int, drafts: Bool) async throws {
        var blocks: [AudioSource: [Float]] = [:]
        for lane in lanes { blocks[lane.source] = try reader.samples(lane.source, from: place, count: Speech.block) }
        if let mic = blocks[.mic], let system = blocks[.system] {
            blocks[.mic] = try await echo?.clean(mic: mic, system: system)
        }
        for index in lanes.indices {
            let found = try await lanes[index].finder.add(blocks[lanes[index].source] ?? [])
            try await handle(found, lane: index, drafts: drafts)
        }
    }

    private mutating func handle(_ found: [SpeechFinder.Found], lane: Int, drafts: Bool) async throws {
        for one in found {
            switch one {
            case .growing(let utterance):
                let length = utterance.samples.count
                guard drafts, length - lanes[lane].drafted >= Self.draftEvery else { continue }
                lanes[lane].drafted = length
                let words = try await words(in: utterance, lane: lane)
                guard let draft = segment(words, of: utterance, lanes[lane].source, isFinal: false) else { continue }
                lanes[lane].showsDraft = true
                send(draft)
            case .ended(let utterance), .split(let utterance, _):
                lanes[lane].drafted = 0
                var words = try await words(in: utterance, lane: lane)
                // Words that only the utterance before it heard are still words.
                if words.isEmpty, let seam = lanes[lane].seam { words = seam.after }
                lanes[lane].seam = nil
                if case .split(_, let split) = one {
                    (words, lanes[lane].seam) = Seam.split(
                        words, near: Speech.seconds(split.place), reach: split.isPause ? 0.5 : 1)
                }
                if let final = segment(words, of: utterance, lanes[lane].source, isFinal: true) {
                    send(final)
                } else if lanes[lane].showsDraft {
                    // It was not speech after all. An empty draft takes the old one off the screen.
                    let start = Speech.ms(utterance.start)
                    send(HeardSegment(
                        source: lanes[lane].source, startMs: start, endMs: start, text: "", isFinal: false))
                }
                lanes[lane].showsDraft = false
            }
        }
    }

    /// The words that were not written yet, timed from the start of the track.
    private func words(in utterance: Utterance, lane: Int) async throws -> [HeardWord] {
        let offset = Speech.seconds(utterance.start)
        let words = try await engine.words(in: utterance.samples).map {
            HeardWord(text: $0.text, start: $0.start + offset, end: $0.end + offset)
        }
        return lanes[lane].seam?.rest(of: words) ?? words
    }

    /// Nil when there are no words.
    private func segment(
        _ words: [HeardWord], of utterance: Utterance, _ source: AudioSource, isFinal: Bool
    ) -> HeardSegment? {
        guard let first = words.first, let last = words.last else { return nil }
        let count = utterance.samples.count
        let start = min(max(0, Speech.samples(first.start) - utterance.start), count - 1)
        let end = min(max(start + 1, Speech.samples(last.end) - utterance.start), count)
        return HeardSegment(
            source: source, startMs: Speech.ms(utterance.start + start), endMs: Speech.ms(utterance.start + end),
            text: words.map(\.text).joined(separator: " "), isFinal: isFinal,
            rms: min(1, Speech.rms(utterance.samples[start..<end])))
    }
}
