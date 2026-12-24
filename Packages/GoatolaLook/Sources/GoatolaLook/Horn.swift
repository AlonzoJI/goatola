import GoatolaKit
import SwiftUI

public enum HornColors: Sendable, Hashable {
    /// On a plain window.
    case plain
    /// On the recording panel.
    case recording

    func color(for source: AudioSource) -> Palette {
        switch (source, self) {
        case (.mic, _): .ink
        case (.system, .plain): .marigoldRing
        case (.system, .recording): .recordingRing
        }
    }
}

/// The horn of a finished meeting. It fills the space it is given.
public struct Horn: View {
    private let segments: [Segment]
    private let size: HornSize
    private let highlighted: Set<Int64>
    private let colors: HornColors

    /// - Parameter highlighted: Segments whose rings light up while the rest go pale. Empty shows every ring.
    public init(
        segments: [Segment], size: HornSize = .large, highlighted: Set<Int64> = [], colors: HornColors = .plain
    ) {
        self.segments = segments
        self.size = size
        self.highlighted = highlighted
        self.colors = colors
    }

    public var body: some View {
        let track = HornTrack(segments: segments)
        let plan = HornPlan.finished(track, size: size)
        let lit = highlighted.isEmpty ? nil : track.litRings(for: highlighted, sliceMs: plan.sliceMs)
        HornCanvas(
            rings: track.rings(sliceMs: plan.sliceMs), lit: lit, colors: colors, talkMs: track.talkMs,
            plan: { _ in plan }, isGrowing: false
        )
        .accessibilityElement()
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel("Meeting horn")
        .accessibilityValue(HornWords.describe(segments: segments, highlighted: highlighted))
    }
}

/// The horn of the meeting being recorded. Pass new segments and drafts as they are heard.
public struct LiveHorn: View {
    private let segments: [Segment]
    private let drafts: [HeardSegment]
    private let size: HornSize
    private let colors: HornColors

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: HornTrack
    @State private var latest: HornTrack

    /// Drafts arrive about once a second, so growing for that long looks steady.
    static let growthSeconds = 1.0
    static let calmUpdateSeconds = 3.0

    public init(
        segments: [Segment], drafts: [HeardSegment] = [], size: HornSize = .large, colors: HornColors = .recording
    ) {
        self.segments = segments
        self.drafts = drafts
        self.size = size
        self.colors = colors
        let track = HornTrack(segments: segments, drafts: drafts)
        _shown = State(initialValue: track)
        _latest = State(initialValue: track)
    }

    public var body: some View {
        let sliceMs = HornPlan.liveSliceMs(talkMs: shown.talkMs, size: size)
        let size = size
        HornCanvas(
            rings: shown.rings(sliceMs: sliceMs), lit: nil, colors: colors, talkMs: shown.talkMs,
            plan: { HornPlan.live(talkMs: $0, sliceMs: sliceMs, size: size) }, isGrowing: true
        )
        .animation(reduceMotion ? nil : .linear(duration: Self.growthSeconds), value: shown.talkMs)
        .onChange(of: HornTrack(segments: segments, drafts: drafts)) { _, track in
            latest = track
            if !reduceMotion { shown = track }
        }
        .task(id: reduceMotion) {
            shown = latest
            while reduceMotion, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.calmUpdateSeconds))
                if shown != latest { shown = latest }
            }
        }
        .accessibilityElement()
        .accessibilityAddTraits([.isImage, .updatesFrequently])
        .accessibilityLabel("Meeting horn, recording")
        .accessibilityValue(HornWords.describe(segments: segments, drafts: drafts))
    }
}

/// Draws rings on the curve. While growing, `talkMs` moves smoothly between updates.
struct HornCanvas: View, Animatable {
    var rings: [HornTrack.Ring]
    var lit: [Int: AudioSource]?
    var colors: HornColors
    var talkMs: Double
    var plan: @Sendable (Double) -> HornPlan
    var isGrowing: Bool

    nonisolated var animatableData: Double {
        get { talkMs }
        set { talkMs = newValue }
    }

    var body: some View {
        // Growth is slow, so 30 pictures a second look the same as 120 and use less power.
        let stepMs = 1_000.0 / 30
        let shownMs = isGrowing ? (talkMs / stepMs).rounded() * stepMs : talkMs
        HornPicture(
            rings: rings, lit: lit, colors: colors, talkMs: shownMs, plan: plan(shownMs), isGrowing: isGrowing
        )
        .equatable()
        .aspectRatio(1, contentMode: .fit)
    }
}

/// One picture of the horn. SwiftUI skips drawing when nothing in it has changed.
private struct HornPicture: View, Equatable {
    let rings: [HornTrack.Ring]
    let lit: [Int: AudioSource]?
    let colors: HornColors
    let talkMs: Double
    let plan: HornPlan
    let isGrowing: Bool

    var body: some View {
        Canvas { context, size in
            let drawing = HornDrawing(
                rings: rings, lit: lit, colors: colors, talkMs: talkMs, plan: plan, isGrowing: isGrowing)
            let scale = min(size.width, size.height) / max(1, drawing.box.width)
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -drawing.box.midX, y: -drawing.box.midY)
            for (color, path) in drawing.paths { context.fill(path, with: .color(color.color)) }
        }
    }
}

/// One path for each color, so even a long meeting takes three fills.
struct HornDrawing {
    private(set) var paths: [Palette: Path] = [:]
    let box: CGRect

    init(
        rings: [HornTrack.Ring], lit: [Int: AudioSource]?, colors: HornColors, talkMs: Double, plan: HornPlan,
        isGrowing: Bool
    ) {
        var corners: [CGPoint] = []
        for (index, ring) in rings.enumerated() {
            guard let span = plan.span(ofRing: index, talkMs: talkMs) else { break }
            let ringCorners = plan.shape.corners(from: span.start, to: span.end, loudness: ring.loudness)
            let color: Palette =
                if let lit { lit[index].map(colors.color(for:)) ?? .faint } else { colors.color(for: ring.source) }
            var path = paths[color] ?? Path()
            path.addLines(ringCorners)
            path.closeSubpath()
            paths[color] = path
            corners += ringCorners
        }
        box = isGrowing ? plan.shape.fullBox() : HornShape.box(around: corners)
    }
}
