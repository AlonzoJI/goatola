import Foundation

/// A stretch of one track with speech in it.
struct Utterance: Sendable, Equatable {
    /// Place of the first sample in the track.
    var start: Int
    var samples: [Float]
}

/// Cuts one track into stretches of speech, so silence never reaches the model.
struct SpeechFinder {
    enum Found: Equatable {
        /// Speech that is still going on.
        case growing(Utterance)
        case ended(Utterance)
        /// Speech that went on too long for the model. The next utterance starts `lead` samples before the split,
        /// so both hear the words around it.
        case split(Utterance, Split)
    }

    struct Split: Equatable {
        /// Place in the track.
        var place: Int
        /// False when nobody paused, so the place says nothing about where a word ends.
        var isPause: Bool
    }

    /// Below this a block counts as silence without asking the model.
    private static let silence: Float = 0.0003
    private static let starts: Float = 0.5
    private static let goesOn: Float = 0.3
    /// Quiet blocks that end an utterance. Three make about 0.8 seconds.
    private static let pause = 3
    /// Blocks kept from before the first loud one, because a word can start softly.
    private static let softStart = 2
    /// 14.3 seconds. The model takes at most 15.
    static let longest = 56 * Speech.block
    /// 3 seconds. Without enough sound around it, the model mishears a word.
    static let lead = 12 * Speech.block

    private let makeDetector: () -> any VoiceDetector
    private var detector: (any VoiceDetector)?
    /// Samples that do not fill a block yet.
    private var waiting: [Float] = []
    /// The utterance so far, or the last quiet blocks.
    private var held: [Float] = []
    private var heldStart = 0
    private var isSpeaking = false
    private var quietBlocks = 0

    init(makeDetector: @escaping () -> any VoiceDetector) { self.makeDetector = makeDetector }

    /// Takes samples in order and returns what they changed.
    mutating func add(_ samples: [Float]) async throws -> [Found] {
        waiting += samples
        var found: [Found] = []
        while waiting.count >= Speech.block {
            let block = Array(waiting.prefix(Speech.block))
            waiting.removeFirst(Speech.block)
            if let one = try await take(block) { found.append(one) }
        }
        return found
    }

    /// Ends the track.
    mutating func finish() async throws -> [Found] {
        let rest = waiting.count
        var found = rest == 0 ? [] : try await add([Float](repeating: 0, count: Speech.block - rest))
        if isSpeaking { found.append(.ended(end(keeping: 0))) }
        return found
    }

    private mutating func take(_ block: [Float]) async throws -> Found? {
        let voice = try await voice(in: block)
        held += block
        guard isSpeaking else {
            if voice >= Self.starts {
                isSpeaking = true
                quietBlocks = 0
                return .growing(Utterance(start: heldStart, samples: held))
            }
            let extra = held.count - Self.softStart * Speech.block
            if extra > 0 {
                held.removeFirst(extra)
                heldStart += extra
            }
            return nil
        }
        quietBlocks = voice >= Self.goesOn ? 0 : quietBlocks + 1
        if quietBlocks == Self.pause {
            // The quiet end may hold the soft start of the next word.
            return .ended(end(keeping: Self.softStart * Speech.block))
        }
        if held.count >= Self.longest {
            let pause = Self.longestPause(in: held)
            let utterance = Utterance(start: heldStart, samples: held)
            let place = pause ?? held.count - Self.lead
            held.removeFirst(place - Self.lead)
            heldStart += place - Self.lead
            return .split(utterance, Split(place: utterance.start + place, isPause: pause != nil))
        }
        return .growing(Utterance(start: heldStart, samples: held))
    }

    private mutating func end(keeping tail: Int) -> Utterance {
        let cut = held.count - tail
        let utterance = Utterance(start: heldStart, samples: Array(held[..<cut]))
        held.removeFirst(cut)
        heldStart += cut
        isSpeaking = false
        return utterance
    }

    private mutating func voice(in block: [Float]) async throws -> Float {
        guard block.contains(where: { abs($0) > Self.silence }) else {
            detector = nil
            return 0
        }
        var current = detector ?? makeDetector()
        let voice = try await current.voice(in: block)
        detector = current
        return voice
    }

    /// The middle of the longest pause, or nil when there is none.
    ///
    /// The sound also stops for about a tenth of a second inside words, such as before the t in "captain", so a
    /// short gap is not a pause. The start is left out, because the utterance before it can cover that part.
    static func longestPause(in samples: [Float]) -> Int? {
        let width = Speech.samples(0.02)
        let levels = stride(from: 0, to: samples.count - width + 1, by: width).map {
            Speech.rms(samples[$0..<($0 + width)])
        }
        guard !levels.isEmpty else { return nil }
        let quiet = 0.1 * levels.sorted()[levels.count * 9 / 10]
        var longest = 0..<0
        var start = 2 * lead / width
        for index in start..<max(start, levels.count) {
            if levels[index] > quiet { start = index + 1 }
            if index + 1 - start > longest.count { longest = start..<(index + 1) }
        }
        guard longest.count * width >= Speech.samples(0.3) else { return nil }
        return (longest.lowerBound + longest.upperBound) / 2 * width
    }
}
