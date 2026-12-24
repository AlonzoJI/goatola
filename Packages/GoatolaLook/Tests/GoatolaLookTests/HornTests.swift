import Foundation
import GoatolaKit
import Testing

@testable import GoatolaLook

private func segment(_ id: Int64, _ source: AudioSource, _ start: Int, _ end: Int, rms: Double? = 0.1) -> Segment {
    Segment(id: id, meetingID: "m", source: source, startMs: start, endMs: end, text: "words", rms: rms)
}

/// The number generator in the design's drawing code.
private struct DesignRandom {
    var seed: Int
    mutating func next() -> Double {
        seed = (seed * 16_807) % 2_147_483_647
        return Double(seed) / 2_147_483_647
    }
}

private func expectCorners(_ corners: [CGPoint], _ expected: [(Double, Double)]) {
    #expect(corners.count == expected.count)
    for (corner, want) in zip(corners, expected) {
        #expect(abs(corner.x - want.0) < 0.006 && abs(corner.y - want.1) < 0.006)
    }
}

// The numbers come from the first and last rings in design/pages/Note.html.
@Test func curveMatchesTheDesign() {
    var random = DesignRandom(seed: 90_210)
    let loudness = (0..<120).map { _ in random.next() }
    let shape = HornShape.large(turns: 2.6)
    func corners(_ index: Int) -> [CGPoint] {
        shape.corners(from: Double(index) / 120, to: (Double(index) + 0.72) / 120, loudness: loudness[index])
    }
    expectCorners(corners(0), [(48.20, 52.47), (47.09, 54.00), (46.67, 53.74), (47.94, 52.31)])
    expectCorners(corners(60), [(44.79, 42.81), (41.44, 38.19), (42.54, 37.25), (45.46, 42.24)])
    expectCorners(corners(119), [(72.63, 39.09), (88.24, 31.56), (90.38, 35.20), (73.89, 41.24)])

    let box = HornShape.box(around: (0..<120).flatMap(corners))
    #expect(abs(box.minX - 19.7) < 0.06 && abs(box.minY - 8.3) < 0.06 && abs(box.width - 71.2) < 0.06)
}

@Test func silenceAddsNothing() {
    let talking = HornTrack(segments: [segment(1, .mic, 0, 10_000)])
    let afterALongPause = HornTrack(segments: [segment(1, .mic, 0, 10_000), segment(2, .system, 600_000, 605_000)])
    #expect(talking.talkMs == 10_000)
    #expect(afterALongPause.talkMs == 15_000)
}

@Test func talkingOverEachOtherCountsOnce() {
    let track = HornTrack(segments: [segment(1, .mic, 0, 10_000), segment(2, .system, 4_000, 6_000), segment(3, .system, 8_000, 14_000)])
    #expect(track.talkMs == 14_000)
    #expect(track.pieces.map(\.start) == [0, 4_000, 8_000])
}

@Test func ringsShowWhoSpokeAndHowLoudly() {
    let track = HornTrack(segments: [segment(1, .mic, 0, 5_000, rms: 0.02), segment(2, .system, 5_000, 10_000, rms: 0.2)])
    let rings = track.rings(sliceMs: 5_000)
    #expect(rings.map(\.source) == [.mic, .system])
    #expect(rings[0].loudness < rings[1].loudness)
    #expect(HornTrack.loudness(rms: nil) == 0.5)
    #expect(HornTrack.loudness(rms: 0) == 0)
    #expect(HornTrack.loudness(rms: 1) == 1)
}

@Test func highlightLightsOnlyItsOwnRings() throws {
    let meeting = Sample.meeting
    let track = HornTrack(segments: meeting.segments)
    let sliceMs = HornPlan.finished(track, size: .large).sliceMs
    let block = try #require(meeting.notes?.enhanced?.blocks.first { $0.id == "ai-4" })
    let lit = track.litRings(for: Set(block.segmentIDs), sliceMs: sliceMs)
    // The guest's answer. The short question before it shares its first ring.
    #expect(lit.values.contains(.system))
    #expect(lit.count < 12)
    for id in meeting.segments.map(\.id) { #expect(!track.litRings(for: [id], sliceMs: sliceMs).isEmpty) }
    #expect(track.litRings(for: [-1], sliceMs: sliceMs).isEmpty)
}

@Test func liveHornNeverHasTooManyRings() {
    for minutes in stride(from: 1.0, through: 240, by: 0.5) {
        for (size, most) in [(HornSize.large, 160.0), (.small, 40)] {
            #expect(minutes * 60_000 / HornPlan.liveSliceMs(talkMs: minutes * 60_000, size: size) <= most)
        }
    }
}

@Test func nothingSaidDrawsNothing() {
    let track = HornTrack(segments: [segment(1, .mic, 5, 5)])
    let plan = HornPlan.finished(track, size: .large)
    #expect(track.rings(sliceMs: plan.sliceMs).isEmpty)
    #expect(HornWords.describe(segments: []) == "Nobody has talked yet.")
}

/// Two hours with a line every four seconds. A frame at 60 a second has 16 ms for everything.
@Test func twoHourMeetingDrawsWithinAFrame() {
    let segments = (0..<1_800).map { index in
        segment(Int64(index), index % 3 == 0 ? .mic : .system, index * 4_000, index * 4_000 + 3_800, rms: 0.08)
    }
    let clock = ContinuousClock()
    var track = HornTrack(segments: [])
    let update = (0..<5).map { _ in clock.measure { track = HornTrack(segments: segments) } }.min() ?? .zero
    let sliceMs = HornPlan.liveSliceMs(talkMs: track.talkMs, size: .large)
    let rings = track.rings(sliceMs: sliceMs)
    let frame = (0..<20).map { _ in
        clock.measure {
            _ = HornDrawing(
                rings: rings, lit: nil, colors: .recording, talkMs: track.talkMs,
                plan: .live(talkMs: track.talkMs, sliceMs: sliceMs, size: .large), isGrowing: true)
        }
    }.min() ?? .zero
    print("Two hours: update \(update), frame \(frame), \(rings.count) rings")
    #expect(rings.count <= 160)
    #expect(frame < .milliseconds(4))
    #expect(update < .milliseconds(30))
}

@Test func voiceOverHearsWhoTalkedAndWhere() {
    let words = HornWords.describe(
        segments: [segment(1, .mic, 0, 30_000), segment(2, .system, 30_000, 120_000)], highlighted: [2])
    #expect(words == "2 minutes long. You did 25 percent of the talking and everyone else did 75 percent. Highlighted at 00:30.")
}
