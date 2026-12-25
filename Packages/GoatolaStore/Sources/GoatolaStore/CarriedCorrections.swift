import GoatolaKit

/// Moves what Jared fixed onto a transcript that was written again from the audio.
struct CarriedCorrections {
    /// How far a line may move between the live transcript and the one from the audio.
    private static let slackMs = 2_000

    /// The new line for each old one, by ID. Lines nobody said again are missing.
    let newIDs: [Int64: Int64]
    /// Corrected text for the new lines, by ID.
    let corrected: [Int64: String]

    init(from old: [Segment], to new: [Segment]) {
        var newIDs: [Int64: Int64] = [:]
        var corrected: [Int64: String] = [:]
        for line in old {
            let near = new.filter {
                $0.source == line.source && $0.startMs < line.endMs + Self.slackMs && $0.endMs > line.startMs - Self.slackMs
            }
            let same = near.filter { Self.words($0.text) == Self.words(line.text) }
            let closest = (same.isEmpty ? near : same).max { Self.overlap($0, line) < Self.overlap($1, line) }
            guard let closest else { continue }
            newIDs[line.id] = closest.id
            guard let fixed = line.correctedText else { continue }
            if !same.isEmpty, corrected[closest.id] == nil {
                corrected[closest.id] = fixed
                continue
            }
            // The line was split another way, so only the words that changed can move.
            for change in Self.changes(from: Self.words(line.text), to: Self.words(fixed)) {
                for target in near {
                    let words = Self.words(corrected[target.id] ?? target.text)
                    guard let place = words.firstRange(of: change.heard) else { continue }
                    corrected[target.id] = (words[..<place.lowerBound] + change.fixed + words[place.upperBound...]).joined(separator: " ")
                    break
                }
            }
        }
        self.newIDs = newIDs
        self.corrected = corrected
    }

    /// Negative when they do not touch, so the nearest line still wins.
    private static func overlap(_ one: Segment, _ other: Segment) -> Int {
        min(one.endMs, other.endMs) - max(one.startMs, other.startMs)
    }

    private static func words(_ text: String) -> [String] { text.split(whereSeparator: \.isWhitespace).map(String.init) }

    /// Runs of words that were replaced, such as "supper lee" by "Supperly".
    private static func changes(from old: [String], to new: [String]) -> [(heard: [String], fixed: [String])] {
        let difference = new.difference(from: old)
        var removed: Set<Int> = []
        var inserted: Set<Int> = []
        for step in difference {
            switch step {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }
        var changes: [(heard: [String], fixed: [String])] = []
        var (i, j) = (0, 0)
        while i < old.count || j < new.count {
            var (heard, fixed): ([String], [String]) = ([], [])
            while i < old.count, removed.contains(i) { heard.append(old[i]); i += 1 }
            while j < new.count, inserted.contains(j) { fixed.append(new[j]); j += 1 }
            if !heard.isEmpty { changes.append((heard, fixed)) }
            if heard.isEmpty, fixed.isEmpty || i < old.count { i += 1; j += 1 }
        }
        return changes
    }
}
