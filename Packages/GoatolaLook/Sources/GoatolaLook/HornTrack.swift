import Foundation
import GoatolaKit

/// The talking in a meeting laid end to end. Silence takes no room, so the horn grows only while someone talks.
struct HornTrack: Equatable, Sendable {
    struct Piece: Equatable, Sendable {
        var segmentID: Int64?
        var source: AudioSource
        /// Milliseconds of talking before this piece, not time on the clock.
        var start: Double
        var end: Double
        var loudness: Double
    }

    struct Ring: Equatable, Sendable {
        var source: AudioSource
        /// From 0 to 1.
        var loudness: Double
    }

    private(set) var pieces: [Piece] = []
    /// Milliseconds during which anyone was talking.
    private(set) var talkMs: Double = 0
    /// When the last words ended on the clock.
    private(set) var clockMs: Double = 0

    init(segments: [Segment], drafts: [HeardSegment] = []) {
        let saved = segments.map {
            (id: Optional($0.id), source: $0.source, start: $0.startMs, end: $0.endMs, rms: $0.rms)
        }
        let heard = drafts.map { (id: Int64?.none, source: $0.source, start: $0.startMs, end: $0.endMs, rms: $0.rms) }
        pieces.reserveCapacity(saved.count + heard.count)
        for spoken in (saved + heard).sorted(by: { $0.start < $1.start }) where spoken.end > spoken.start {
            // When two people talk at once, the later piece starts inside the earlier one.
            let overlap = max(0, clockMs - Double(spoken.start))
            let start = talkMs - overlap
            let end = start + Double(spoken.end - spoken.start)
            pieces.append(
                Piece(
                    segmentID: spoken.id, source: spoken.source, start: start, end: end,
                    loudness: Self.loudness(rms: spoken.rms)))
            talkMs = max(talkMs, end)
            clockMs = max(clockMs, Double(spoken.end))
        }
    }

    /// Maps the range of normal speech, about -30 to -16 decibels, to 0 through 1.
    static func loudness(rms: Double?) -> Double {
        guard let rms, rms.isFinite else { return 0.5 }
        guard rms > 0 else { return 0 }
        return min(1, max(0, (20 * log10(rms) + 30) / 14))
    }

    /// One ring for each slice. Whoever talked most in a slice gives it its color.
    func rings(sliceMs: Double) -> [Ring] {
        guard talkMs > 0, sliceMs > 0 else { return [] }
        let count = Self.ringCount(talkMs: talkMs, sliceMs: sliceMs)
        var talk = Array(repeating: [AudioSource: (ms: Double, loud: Double)](), count: count)
        for piece in pieces {
            forEachSlice(of: piece, sliceMs: sliceMs, count: count) { index, overlap in
                var spoken = talk[index][piece.source] ?? (0, 0)
                spoken.ms += overlap
                spoken.loud += overlap * piece.loudness
                talk[index][piece.source] = spoken
            }
        }
        return talk.map { slice in
            let mic = slice[.mic] ?? (0, 0)
            let system = slice[.system] ?? (0, 0)
            let most = mic.ms > system.ms ? mic : system
            return Ring(source: mic.ms > system.ms ? .mic : .system, loudness: most.ms > 0 ? most.loud / most.ms : 0)
        }
    }

    /// The rings to light for some lines, and who was talking in each.
    func litRings(for segmentIDs: Set<Int64>, sliceMs: Double) -> [Int: AudioSource] {
        guard talkMs > 0, sliceMs > 0, !segmentIDs.isEmpty else { return [:] }
        let count = Self.ringCount(talkMs: talkMs, sliceMs: sliceMs)
        var lit: [Int: (source: AudioSource, ms: Double)] = [:]
        for piece in pieces {
            guard let id = piece.segmentID, segmentIDs.contains(id) else { continue }
            var touched: [(index: Int, ms: Double)] = []
            forEachSlice(of: piece, sliceMs: sliceMs, count: count) { touched.append(($0, $1)) }
            // Skip rings a line barely touches, but always light at least one.
            let mostMs = touched.map(\.ms).max() ?? 0
            for ring in touched where ring.ms >= min(sliceMs / 4, mostMs) {
                if ring.ms > lit[ring.index]?.ms ?? 0 { lit[ring.index] = (piece.source, ring.ms) }
            }
        }
        return lit.mapValues(\.source)
    }

    private static func ringCount(talkMs: Double, sliceMs: Double) -> Int {
        // The small allowance stops rounding from adding an empty ring at the end.
        max(1, Int((talkMs / sliceMs - 1e-6).rounded(.up)))
    }

    private func forEachSlice(of piece: Piece, sliceMs: Double, count: Int, _ body: (Int, Double) -> Void) {
        let first = min(count - 1, Int(piece.start / sliceMs))
        let last = min(count - 1, Int(piece.end / sliceMs))
        for index in first...last {
            let overlap = min(piece.end, Double(index + 1) * sliceMs) - max(piece.start, Double(index) * sliceMs)
            if overlap > 0 { body(index, overlap) }
        }
    }
}
