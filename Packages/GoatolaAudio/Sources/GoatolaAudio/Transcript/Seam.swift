/// Where the words of two overlapping utterances are joined, so each word is written once.
///
/// The first utterance gives the words before the seam and the next one gives the words after it. Both hear a few
/// seconds on each side of it, so neither has to guess at half a word.
struct Seam {
    /// How many words on each side are compared.
    private static let compared = 4
    /// Seconds the same word can move between two hearings.
    private static let drift = 0.6
    /// Seconds that one matching word outweighs.
    private static let matchWorth = 0.15

    /// Place in the track, in seconds.
    let time: Double
    /// Words of the first utterance around the seam. Those after it have not been written yet.
    private let before: [String]
    let after: [HeardWord]

    /// Splits words at the widest gap close to a place. A pause can fall inside a word, so it is only a hint.
    /// - Parameters:
    ///   - words: Timed from the start of the track.
    ///   - place: Seconds from the start of the track.
    ///   - reach: How many seconds from that place the seam can lie.
    /// - Returns: The words to write now, and the seam.
    static func split(_ words: [HeardWord], near place: Double, reach: Double) -> (written: [HeardWord], seam: Seam) {
        var best = (count: words.count { ($0.start + $0.end) / 2 < place }, gap: -Double.infinity, time: place)
        for index in words.indices.dropFirst() {
            // In steps of 10 ms, so rounding does not decide between equal gaps.
            let gap = ((words[index].start - words[index - 1].end) * 100).rounded()
            let time = (words[index].start + words[index - 1].end) / 2
            let isCloser = gap == best.gap && abs(time - place) < abs(best.time - place)
            if abs(time - place) < reach, gap > best.gap || isCloser { best = (index, gap, time) }
        }
        let written = Array(words[..<best.count])
        let seam = Seam(
            time: best.time, before: written.suffix(compared).map { plain($0.text) }, after: Array(words[best.count...]))
        return (written, seam)
    }

    /// Leaves out the words of the next utterance that were already written.
    func rest(of words: [HeardWord]) -> [HeardWord] {
        let texts = words.map { Self.plain($0.text) }
        let next = after.prefix(Self.compared).map { Self.plain($0.text) }
        var best = (count: words.count { ($0.start + $0.end) / 2 < time }, cost: Double.infinity)
        for count in 0...words.count {
            let sides = [count > 0 ? words[count - 1].end : nil, count < words.count ? words[count].start : nil]
                .compactMap { $0 }
            // The seam can lie anywhere in the gap between two words.
            guard let low = sides.min(), let high = sides.max() else { continue }
            let distance = max(0, low - time, time - high)
            guard distance <= Self.drift else { continue }
            let matches =
                zip(before.reversed(), texts[..<count].reversed()).prefix { $0 == $1 }.count
                + zip(next, texts[count...]).prefix { $0 == $1 }.count
            let cost = distance - Self.matchWorth * Double(matches)
            if cost < best.cost { best = (count, cost) }
        }
        return Array(words[best.count...])
    }

    private static func plain(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}
