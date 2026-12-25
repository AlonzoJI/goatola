import GoatolaKit

/// How one kept note differs in shape from what the model wrote.
struct NoteEdits {
    enum Resize { case shorter, longer }

    let meetingID: String
    /// Headings Jared typed that the model had not written, by key.
    private(set) var added: [String: Added] = [:]
    private(set) var written: Set<String> = []
    private(set) var cut: Set<String> = []
    /// Pairs of headings that swapped sides, the one now first listed first.
    private(set) var swapped: Set<Pair> = []
    /// Headings in both versions.
    private(set) var shared: Set<String> = []
    private(set) var resized: [String: Resize] = [:]
    private(set) var wholeNote: Resize?
    private(set) var wording: Set<Wording> = []

    struct Added {
        var title: String
        /// The heading above it.
        var after: String?
    }

    struct Pair: Hashable {
        var first: String
        var second: String
        var reversed: Pair { Pair(first: second, second: first) }
    }

    enum Wording { case direct, softer, firstPerson }

    init(_ pair: NotePair) {
        meetingID = pair.meetingID
        let before = NoteShape(pair.written)
        let after = NoteShape(pair.kept)
        let keptText = Dictionary(pair.kept.blocks.map { ($0.id, $0.text) }) { first, _ in first }
        written = Set(before.parts.map(\.key))
        let keptKeys = Set(after.parts.map(\.key))
        shared = written.intersection(keptKeys)

        for (index, part) in after.parts.enumerated() where !written.contains(part.key) {
            if let title = part.typedTitle, added[part.key] == nil {
                added[part.key] = Added(title: title, after: index > 0 ? after.parts[index - 1].key : nil)
            }
        }
        // A heading that was renamed is still there, so it was not cut.
        cut = Set(
            before.parts.filter { part in
                !keptKeys.contains(part.key) && part.headingID.map { keptText[$0] == nil } ?? true
            }.map(\.key))

        let order = shared.sorted()
        for first in order {
            for second in order where first != second {
                guard let a = before.place(of: first), let b = before.place(of: second),
                    let c = after.place(of: first), let d = after.place(of: second)
                else { continue }
                if a > b, c < d { swapped.insert(Pair(first: first, second: second)) }
            }
        }

        var wordsBefore = 0
        var wordsLeft = 0
        var wordsAfter = 0
        let writtenIDs = Set(pair.written.blocks.filter { $0.rawLineID == nil }.map(\.id))
        for part in before.parts where !cut.contains(part.key) {
            // Counted line by line, so a heading typed in the middle does not look like a cut.
            let left = part.blockIDs.filter(writtenIDs.contains).compactMap { keptText[$0]?.wordCount }.reduce(0, +)
            let now = max(left, after.part(part.key)?.words ?? 0)
            resized[part.key] = Self.resize(from: part.words, left: left, now: now)
            wordsBefore += part.words
            wordsLeft += left
            wordsAfter += now
        }
        wholeNote = Self.resize(from: wordsBefore, left: wordsLeft, now: wordsAfter)
        wording = Self.wording(pair, keptText: keptText)
    }

    private static func resize(from before: Int, left: Int, now: Int) -> Resize? {
        guard before >= 12 else { return nil }
        if now * 10 <= before * 6 { return .shorter }
        if now * 10 >= before * 15 { return .longer }
        return nil
    }

    // MARK: Wording

    private static let hedges: Set<String> = [
        "maybe", "perhaps", "seemed", "seems", "seem", "somewhat", "possibly", "probably", "slightly", "fairly", "might",
        "appeared", "appears",
    ]
    private static let firstPerson: Set<String> = ["i", "me", "my", "i'm", "i'd", "i've", "i'll"]
    private static let thirdPerson: Set<String> = ["they", "their", "them", "he", "she", "his", "her", "candidate", "candidate's"]

    /// Looks only at small words like maybe and I in lines the model wrote and Jared reworded.
    private static func wording(_ pair: NotePair, keptText: [String: String]) -> Set<Wording> {
        var hedgesGone = 0
        var switched = 0
        for block in pair.written.blocks where block.author == .ai {
            guard let text = keptText[block.id], text != block.text else { continue }
            let before = words(block.text)
            let after = words(text)
            let gone = count(hedges, before) - count(hedges, after)
            // Cutting a line down is not a choice about tone.
            if gone < 0 || after.count * 2 > before.count { hedgesGone += gone }
            if count(firstPerson, after) > count(firstPerson, before), count(thirdPerson, after) < count(thirdPerson, before) {
                switched += 1
            }
        }
        var found: Set<Wording> = []
        if hedgesGone > 0 { found.insert(.direct) }
        if hedgesGone < 0 { found.insert(.softer) }
        if switched > 0 { found.insert(.firstPerson) }
        return found
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().replacing("’", with: "'").split { !$0.isLetter && $0 != "'" }.map(String.init)
    }

    private static func count(_ set: Set<String>, _ words: [String]) -> Int { words.count(where: set.contains) }
}
