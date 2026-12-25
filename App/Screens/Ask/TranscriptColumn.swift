import GoatolaAsk
import GoatolaKit
import GoatolaLook
import SwiftUI

/// Every line that was heard. Selecting some lists the words that were probably misheard.
struct TranscriptColumn: View {
    let segments: [Segment]
    let drafts: [HeardSegment]
    let isRecording: Bool
    @Bindable var corrections: CorrectionSession
    /// The line an answer came from.
    @Binding var source: Segment.ID?
    @State private var frames = RowFrames()
    @FocusState private var isFocused: Bool
    @LookScale private var scale

    /// Not observed, because only a drag reads it.
    private final class RowFrames { var rows: [Segment.ID: CGRect] = [:] }
    private nonisolated static let space = "transcript"
    private static let panelScrollID = "corrections"

    static func name(_ source: AudioSource) -> String { source == .mic ? "You" : "Guest" }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(segments) { segment in
                        line(segment)
                        if segment.id == panelID { indented { panel }.id(Self.panelScrollID) }
                        if let fix = corrections.lastFix, fix.anchor == segment.id { indented { undo(fix) } }
                    }
                    ForEach(drafts, id: \.source) { draft in
                        SpokenLine(source: draft.source) {
                            Text(verbatim: draft.text).textStyle(.transcript).foregroundStyle(.look(.gray))
                        }
                    }
                    if segments.isEmpty, drafts.isEmpty {
                        Text(isRecording ? "Words show up here as people talk." : "Nothing was heard in this meeting.")
                            .textStyle(.transcript).foregroundStyle(.look(.gray))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .coordinateSpace(.named(Self.space))
            }
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            // New lines keep the end in view, unless a line is picked. Then the page stays put.
            .defaultScrollAnchor(corrections.selection.isEmpty && source == nil ? .bottom : .top, for: .sizeChanges)
            .scrollIndicators(.automatic)
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .onKeyPress(keys: [.upArrow, .downArrow], phases: [.down, .repeat]) { press in
                source = nil
                corrections.move(
                    by: press.key == .upArrow ? -1 : 1, extending: press.modifiers.contains(.shift), in: segments)
                if let line = corrections.current { scroll.scrollTo(line) }
                return .handled
            }
            .onKeyPress(.escape) {
                guard !corrections.selection.isEmpty || source != nil else { return .ignored }
                corrections.clear()
                source = nil
                return .handled
            }
            .task(id: panelStep) {
                guard panelStep > 1 else { return }
                // The list takes its room first.
                try? await Task.sleep(for: .milliseconds(50))
                scroll.scrollTo(Self.panelScrollID)
            }
            .onChange(of: source) {
                if let source { scroll.scrollTo(source, anchor: .center) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(isRecording ? "Live transcript" : "Transcript")
        .overlay(alignment: .leading) {
            // Shows where the keyboard is before anything is selected.
            if isFocused, corrections.selection.isEmpty {
                Rectangle().fill(.look(.ink)).frame(width: 2).offset(x: -14).accessibilityHidden(true)
            }
        }
    }

    private func line(_ segment: Segment) -> some View {
        let isSelected = corrections.selection.contains(segment.id)
        return SpokenLine(source: segment.source) {
            if isSelected || source == segment.id {
                HighlightedText(segment.bestText)
            } else {
                Text(verbatim: segment.bestText).textStyle(.transcript).foregroundStyle(.look(.ink))
            }
        }
        .contentShape(Rectangle())
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { [frames] in
            frames.rows[segment.id] = $0
        }
        .onDisappear { [frames] in frames.rows[segment.id] = nil }
        .gesture(selecting(segment))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            Text(verbatim: "\(Self.name(segment.source)) at \(LookFormat.clock(segment.startMs)). \(segment.bestText)"))
        .accessibilityHint("Lists words that were probably misheard")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { select(segment.id, extending: false) }
        .id(segment.id)
    }

    /// A click picks one line, and Shift or a drag picks the lines between.
    private func selecting(_ segment: Segment) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
            .onChanged { drag in
                if drag.translation == .zero {
                    isFocused = true
                    select(segment.id, extending: NSEvent.modifierFlags.contains(.shift))
                } else if let over = frames.rows.first(where: { $0.value.minY <= drag.location.y && drag.location.y <= $0.value.maxY })?.key {
                    if over != corrections.current { select(over, extending: true) }
                }
            }
    }

    private func select(_ id: Segment.ID, extending: Bool) {
        source = nil
        corrections.select(id, extending: extending, in: segments)
    }

    // MARK: Corrections

    private var panelID: Segment.ID? { segments.last { corrections.selection.contains($0.id) }?.id }

    /// Changes when the panel has something new to show.
    private var panelStep: Int {
        switch corrections.phase {
        case .idle: 0
        case .looking: 1
        case .nothing: 2
        case .failed: 3
        case .found: 4
        }
    }

    private func indented(@ViewBuilder _ content: () -> some View) -> some View {
        content().padding(.leading, 72 * scale).padding(.bottom, 6)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Corrections for the selected text")
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch corrections.phase {
            case .idle: EmptyView()
            case .looking: Text("Looking for misheard words.").textStyle(.body).foregroundStyle(.look(.gray))
            case .found(let found):
                CorrectionsList(found, chosen: $corrections.chosen) { picked, scope in
                    Task { await corrections.fix(picked, scope) }
                }
            case .nothing:
                Text("Nothing here sounds misheard.").textStyle(.body).foregroundStyle(.look(.gray))
            case .failed(let error): FailureWords(error) { corrections.look() }
            }
            if corrections.couldNotSave { Text("That could not be saved. Try again.").textStyle(.body) }
            if !fixedLines.isEmpty {
                Button("Use the words first heard") { Task { await corrections.useFirstWords(fixedLines) } }
                    .buttonStyle(.look(.quiet, size: .regular))
            }
        }
    }

    private var fixedLines: [Segment] {
        segments.filter { corrections.selection.contains($0.id) && $0.correctedText != nil }
    }

    private func undo(_ fix: CorrectionSession.Fix) -> some View {
        HStack(spacing: 12) {
            Text(fix.edits.count == 1 ? "Changed 1 line." : "Changed \(fix.edits.count) lines.")
                .textStyle(.body).foregroundStyle(.look(.gray))
            Button("Undo") { Task { await corrections.undo() } }.buttonStyle(.look(.quiet, size: .regular))
        }
    }
}

/// Who spoke, then what they said.
private struct SpokenLine<Words: View>: View {
    let source: AudioSource
    @ViewBuilder let words: () -> Words
    @LookScale private var scale

    var body: some View {
        HStack(alignment: .top, spacing: 14 * scale) {
            Text(TranscriptColumn.name(source)).textStyle(LookTextStyle.transcript.weight(.medium))
                .foregroundStyle(.look(source == .mic ? .ink : .gray))
                .frame(width: 58 * scale, alignment: .leading)
            words().frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

/// Why something did not work, with a way to try it again.
struct FailureWords: View {
    let error: any Error
    let retry: () -> Void
    @Environment(AppModel.self) private var app

    init(_ error: any Error, retry: @escaping () -> Void) {
        self.error = error
        self.retry = retry
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(app.askWords(for: error)).textStyle(.body).foregroundStyle(.look(.ink))
                .fixedSize(horizontal: false, vertical: true)
            Button("Try again", action: retry).buttonStyle(.look(.quiet, size: .regular))
        }
    }
}
