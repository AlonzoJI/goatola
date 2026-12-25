import Foundation
import GoatolaKit
import Observation

/// Selecting lines of a transcript, fixing the words in them and taking fixes back.
@MainActor @Observable
public final class CorrectionSession {
    public enum Phase {
        case idle
        case looking
        case found([Correction])
        case nothing
        case failed(any Error)
    }

    /// One press of a fix button, kept until it is undone.
    public struct Fix {
        /// The line to show Undo under.
        public let anchor: Segment.ID
        public let edits: [SegmentEdit]
        /// Words this added to the personal list, with what the list said before.
        let words: [(heard: String, before: WordFix?)]
    }

    public private(set) var selection: Set<Segment.ID> = []
    public private(set) var phase = Phase.idle
    public private(set) var couldNotSave = false
    /// The IDs of the ticked fixes.
    public var chosen: Set<Correction.ID> = []

    private var anchor: Segment.ID?
    private var cursor: Segment.ID?
    private var fixes: [Fix] = []
    private var looking: Task<Void, Never>?
    private let meetingID: String
    private let store: any MeetingStore
    private let makeCorrector: @MainActor () throws -> any TranscriptCorrector
    private let delay: Duration
    private static let nearbyLines = 6

    /// - Parameter delay: How long a selection must rest before it is checked.
    public init(
        meetingID: String, store: any MeetingStore, delay: Duration = .milliseconds(400),
        corrector: @escaping @MainActor () throws -> any TranscriptCorrector
    ) {
        self.meetingID = meetingID
        self.store = store
        self.delay = delay
        makeCorrector = corrector
    }

    public var lastFix: Fix? { fixes.last }

    // MARK: Selecting

    /// - Parameter extending: Selects everything from the first line picked to this one.
    public func select(_ id: Segment.ID, extending: Bool = false, in segments: [Segment]) {
        let ids = segments.map(\.id)
        guard let end = ids.firstIndex(of: id) else { return }
        let start = extending ? anchor.flatMap(ids.firstIndex(of:)) ?? end : end
        anchor = ids[start]
        cursor = id
        let new = Set(ids[min(start, end)...max(start, end)])
        guard new != selection else { return }
        selection = new
        look()
    }

    /// Moves the selection up or down from the keyboard. Starts at the newest line.
    public func move(by step: Int, extending: Bool, in segments: [Segment]) {
        guard let last = segments.indices.last else { return }
        let from = cursor.flatMap { id in segments.firstIndex { $0.id == id } }
        let to = from.map { min(max($0 + step, 0), last) } ?? last
        select(segments[to].id, extending: extending, in: segments)
    }

    /// Where the keyboard is, so the line can be scrolled into view.
    public var current: Segment.ID? { cursor }

    public func clear() {
        looking?.cancel()
        selection = []
        chosen = []
        anchor = nil
        cursor = nil
        phase = .idle
        couldNotSave = false
    }

    public func look() {
        looking?.cancel()
        couldNotSave = false
        chosen = []
        phase = .looking
        looking = Task { [delay, selection] in
            do {
                try await Task.sleep(for: delay)
                let found = try await suggestions(for: selection)
                guard !Task.isCancelled else { return }
                chosen = await startingChoice(found)
                phase = found.isEmpty ? .nothing : .found(found)
            } catch {
                if !Task.isCancelled { phase = .failed(error) }
            }
        }
    }

    /// Everything is ticked except one name for another, unless Jared accepted that swap before.
    private func startingChoice(_ found: [Correction]) async -> Set<Correction.ID> {
        let accepted = (try? await store.wordList()) ?? []
        return Set(
            found.filter { fix in
                !Wording.swapsNames(fix.heard, fix.suggested)
                    || accepted.contains { $0.heard.lowercased() == fix.heard.lowercased() && $0.correct == fix.suggested }
            }.map(\.id))
    }

    /// For tests.
    func looked() async { await looking?.value }

    private func suggestions(for selection: Set<Segment.ID>) async throws -> [Correction] {
        guard let detail = try await store.detail(meetingID) else { throw StoreError.notFound(meetingID) }
        let segments = detail.segments
        let picked = segments.indices.filter { selection.contains(segments[$0].id) }
        guard let first = picked.first, let last = picked.last else { return [] }
        let around = max(0, first - Self.nearbyLines)...min(segments.count - 1, last + Self.nearbyLines)
        var files: [TemplateFile] = []
        if let templateID = detail.template?.templateID { files = try await store.templateFiles(templateID) }
        let context = CorrectionContext(
            nearby: around.filter { !picked.contains($0) }.map { segments[$0] }, guests: detail.guests, files: files,
            screens: detail.screens, wordList: try await store.wordList())
        return try await makeCorrector().suggest(for: picked.map { segments[$0] }, context: context)
    }

    // MARK: Fixing

    public func fix(_ corrections: [Correction], _ scope: CorrectionScope) async {
        guard !corrections.isEmpty else { return }
        couldNotSave = false
        do {
            let segments = try await store.detail(meetingID)?.segments ?? []
            let edits = try makeCorrector().edits(for: corrections, scope: scope, in: segments)
            guard !edits.isEmpty else { return phase = .nothing }
            try await store.setCorrections(Self.changes(edits.map { ($0.segmentID, $0.after) }))
            var words: [(heard: String, before: WordFix?)] = []
            // The text is fixed by now, so a word list that can't be saved must not hide Undo.
            let list = (try? await store.wordList()) ?? []
            for word in corrections where !words.contains(where: { $0.heard == word.heard }) {
                guard (try? await store.saveWord(WordFix(heard: word.heard, correct: word.suggested))) != nil else { continue }
                words.append((word.heard, list.first { $0.heard == word.heard }))
            }
            fixes.append(Fix(anchor: corrections[0].segmentID, edits: edits, words: words))
            clear()
        } catch { couldNotSave = true }
    }

    /// Goes back to the words first heard, for a fix made any time ago.
    public func useFirstWords(_ segments: [Segment]) async {
        let edits = segments.filter { $0.correctedText != nil }
            .map { SegmentEdit(segmentID: $0.id, before: $0.correctedText, after: nil) }
        guard let first = edits.first else { return }
        do {
            try await store.setCorrections(Self.changes(edits.map { ($0.segmentID, $0.after) }))
            fixes.append(Fix(anchor: first.segmentID, edits: edits, words: []))
            clear()
        } catch { couldNotSave = true }
    }

    /// Takes back the newest fix, and the words it added to the list. Press again for the one before it.
    public func undo() async {
        guard let fix = fixes.last else { return }
        do {
            try await store.setCorrections(Self.changes(fix.edits.map { ($0.segmentID, $0.before) }))
            fixes.removeLast()
            couldNotSave = false
            for word in fix.words {
                if let before = word.before {
                    try? await store.saveWord(before)
                } else {
                    try? await store.removeWord(heard: word.heard)
                }
            }
        } catch { couldNotSave = true }
    }

    private static func changes(_ edits: [(Int64, String?)]) -> [Int64: String?] {
        Dictionary(edits, uniquingKeysWith: { $1 })
    }
}
