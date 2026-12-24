import CoreGraphics
import Foundation

/// One picture of the window with what is needed to compare it with others.
struct Look: Sendable {
    let atMs: Int
    let fingerprint: Fingerprint
    let text: ScreenText
    /// Tiles that were moving when it was taken, such as a playing video.
    let ignored: Tiles
    /// How many times the window was seen showing this.
    var timesSeen = 1

    /// `changed` is the share of the picture that differs, from `change(from:)`.
    func isWorthKeeping(nextTo other: Look, changed: Double) -> Bool {
        guard changed >= ChangeSpotter.smallestChange else { return false }
        let new = text.newWords(comparedWith: other.text)
        if min(text.words.count, other.text.words.count) < 5 { return changed >= 0.06 || new >= 0.5 }
        if text.isShifted(from: other.text) { return new >= 0.25 }
        // With the same words in the same places, a chart or a design has to change instead.
        return new >= 0.1 || changed >= 0.08
    }

    /// Higher when it holds more, stayed up longer and repeats less of the others.
    func usefulness(among others: [(look: Look, changed: Double)]) -> Double {
        let closest = others.map { likeness(to: $0.look, changed: $0.changed) }.max() ?? 0
        return (1 - closest) * log2(2 + Double(text.words.count) + 20 * fingerprint.detail)
            * log2(2 + Double(min(timesSeen, 60)))
    }

    /// From 0 for nothing in common to 1 for the same picture.
    private func likeness(to other: Look, changed: Double) -> Double {
        guard min(text.words.count, other.text.words.count) >= 5 else { return max(0, 1 - 2 * changed) }
        return min(1 - text.newWords(comparedWith: other.text), 1 - changed)
    }

    func change(from other: Look) -> Double {
        var ignored = ignored
        ignored.formUnion(other.ignored)
        ignored.formUnion(text.clocks)
        ignored.formUnion(other.text.clocks)
        return fingerprint.changes(from: other.fingerprint).subtracting(ignored).share
    }
}

/// The saved screens of one meeting. Holds file paths and never touches the files.
struct Shelf {
    static let most = 10

    enum Decision: Equatable {
        /// Nearly the same as the screen at this path.
        case alreadySaved(String)
        /// Jared deleted this one, so it stays deleted.
        case unwanted
        case notUseful
        case save(dropping: String?)
    }

    private(set) var saved: [String: Look] = [:]
    /// How much each two saved screens differ, because comparing pictures is the slow part.
    private var differences: [Set<String>: Double] = [:]
    /// Pictures of deleted screens without their text. Cleared when the watching stops.
    private var unwanted: [Fingerprint] = []

    func decide(on look: Look) -> Decision {
        if unwanted.contains(where: { look.fingerprint.changes(from: $0).share < 0.08 }) { return .unwanted }
        let changes = saved.mapValues { look.change(from: $0) }
        let same = saved.first { path, kept in !look.isWorthKeeping(nextTo: kept, changed: changes[path] ?? 0) }
        if let same { return .alreadySaved(same.key) }
        guard saved.count >= Self.most else { return .save(dropping: nil) }

        let ranked = saved.map { path, kept in
            var others = saved.filter { $0.key != path }.map { ($0.value, differences[[path, $0.key]] ?? 0) }
            others.append((look, changes[path] ?? 0))
            return (path: path, usefulness: kept.usefulness(among: others))
        }
        guard let weakest = ranked.min(by: { ($0.usefulness, $0.path) < ($1.usefulness, $1.path) }) else {
            return .notUseful
        }
        let usefulness = look.usefulness(among: saved.map { ($0.value, changes[$0.key] ?? 0) })
        return usefulness > weakest.usefulness ? .save(dropping: weakest.path) : .notUseful
    }

    mutating func add(_ look: Look, at path: String) {
        for (other, kept) in saved { differences[[path, other]] = look.change(from: kept) }
        saved[path] = look
    }

    @discardableResult
    mutating func drop(_ path: String) -> Look? {
        differences = differences.filter { !$0.key.contains(path) }
        return saved.removeValue(forKey: path)
    }

    mutating func sawAgain(_ path: String) { saved[path]?.timesSeen += 1 }

    /// Forgets the text and keeps the slot free. The same picture is not saved again.
    mutating func delete(_ path: String) {
        guard let look = drop(path) else { return }
        unwanted.append(look.fingerprint)
    }

    mutating func forgetUnwanted() { unwanted = [] }
}
