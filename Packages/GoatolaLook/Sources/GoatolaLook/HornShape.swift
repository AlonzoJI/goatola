import Foundation

public enum HornSize: Sendable, Hashable {
    /// The live meeting and the finished note.
    case large
    /// Rows, the menu bar and the bar above the transcript.
    case small
}

/// The curve of the horn, ported from `design/source/Live.dc.html` and `Main.dc.html`.
struct HornShape: Equatable, Sendable {
    var tipRadius: Double
    /// How many times wider the open end is than the tip.
    var growth: Double
    var startAngle: Double
    /// The part of each slice that is filled. The rest is the gap before the next ring.
    var filled: Double
    /// Half the width of a silent ring, as a share of its distance from the middle.
    var quietWidth: Double
    var loudWidth: Double
    var turns: Double

    static func large(turns: Double) -> Self {
        Self(
            tipRadius: 4, growth: 8.6, startAngle: 2.2, filled: 0.72, quietWidth: 0.13, loudWidth: 0.28, turns: turns)
    }

    static func small(turns: Double) -> Self {
        Self(
            tipRadius: 5, growth: 7.4, startAngle: 2.6, filled: 0.8, quietWidth: 0.2, loudWidth: 0.32, turns: turns)
    }

    static func shape(_ size: HornSize, turns: Double) -> Self {
        size == .large ? .large(turns: turns) : .small(turns: turns)
    }

    /// The four corners of a ring. 0 is the tip and 1 is the open end.
    func corners(from start: Double, to end: Double, loudness: Double) -> [CGPoint] {
        let half = quietWidth + (loudWidth - quietWidth) * loudness
        return [
            point(at: start, 1 - half), point(at: start, 1 + half),
            point(at: end, 1 + half), point(at: end, 1 - half),
        ]
    }

    /// A square that fits even the loudest rings, so the horn holds still while its last ring changes.
    func fullBox() -> CGRect {
        let steps = 96
        let edges = (0...steps).flatMap { step in
            let place = Double(step) / Double(steps)
            return [point(at: place, 1 - loudWidth), point(at: place, 1 + loudWidth)]
        }
        return Self.box(around: edges)
    }

    static func box(around points: [CGPoint]) -> CGRect {
        let xs = points.map(\.x), ys = points.map(\.y)
        guard let left = xs.min(), let right = xs.max(), let top = ys.min(), let bottom = ys.max() else { return .zero }
        let side = max(right - left, bottom - top) + 1
        return CGRect(x: (left + right - side) / 2, y: (top + bottom - side) / 2, width: side, height: side)
    }

    private func point(at place: Double, _ spread: Double) -> CGPoint {
        let angle = startAngle + turns * 2 * .pi * place
        let radius = tipRadius * pow(growth, place) * spread
        return CGPoint(x: 50 + radius * cos(angle), y: 50 + radius * sin(angle))
    }
}

/// How talking maps onto the curve.
struct HornPlan: Equatable, Sendable {
    var sliceMs: Double
    /// The talking that fills the whole curve.
    var fullMs: Double
    var shape: HornShape

    /// A finished meeting always fills its curve. Longer meetings curl further.
    static func finished(_ track: HornTrack, size: HornSize) -> Self {
        let count: Double
        let turns: Double
        switch size {
        case .large:
            count = min(120, max(12, (track.talkMs / 3_000).rounded(.down)))
            turns = 0.75 + 1.85 * count / 120
        case .small:
            let minutes = min(90, track.clockMs / 60_000)
            count = (12 + minutes * 0.5).rounded()
            turns = 0.75 + minutes / 48
        }
        return Self(
            sliceMs: max(1, track.talkMs) / count, fullMs: max(1, track.talkMs), shape: .shape(size, turns: turns))
    }

    /// A live horn curls as it grows. Rings keep their edges, and pairs join up when there are too many to see.
    static func live(talkMs: Double, sliceMs: Double, size: HornSize) -> Self {
        // For the first minute the horn grows along a curve that is already there.
        let fullMs = max(60_000, talkMs)
        let curl = 1 - exp(-fullMs / 240_000)
        let turns = size == .large ? 0.75 + 1.85 * curl : 0.75 + 0.95 * curl
        return Self(sliceMs: sliceMs, fullMs: fullMs, shape: .shape(size, turns: turns))
    }

    static func liveSliceMs(talkMs: Double, size: HornSize) -> Double {
        let mostRings: Double = size == .large ? 160 : 40
        var sliceMs: Double = 5_000
        while talkMs / sliceMs > mostRings { sliceMs *= 2 }
        return sliceMs
    }

    /// Where a ring starts and ends on the curve, or nil when talking has not reached it yet.
    func span(ofRing index: Int, talkMs: Double) -> (start: Double, end: Double)? {
        let start = Double(index) * sliceMs
        guard start < talkMs else { return nil }
        return (start / fullMs, min(talkMs, start + sliceMs * shape.filled) / fullMs)
    }
}
