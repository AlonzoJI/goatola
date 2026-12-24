import GoatolaKit
import SwiftUI

/// One line of a finished note: what Jared typed, then what the model added to it.
public struct NoteLineContent: Identifiable, Sendable, Hashable {
    /// Nil when the model wrote the whole line.
    public var typed: NoteBlock?
    public var added: [NoteBlock]

    public var id: String { typed?.id ?? added.first?.id ?? "" }
    public var indent: Int { typed?.indent ?? added.first?.indent ?? 0 }
    public var kind: NoteBlockKind { typed?.kind ?? added.first?.kind ?? .line }

    public init(typed: NoteBlock?, added: [NoteBlock] = []) {
        self.typed = typed
        self.added = added
    }

    /// Puts each gray sentence after the line it extends.
    public static func lines(in note: NoteDocument) -> [Self] {
        var lines: [Self] = []
        var lineOfBlock: [String: Int] = [:]
        for block in note.blocks {
            if block.author == .ai, let index = block.extendsBlockID.flatMap({ lineOfBlock[$0] }) {
                lines[index].added.append(block)
                lineOfBlock[block.id] = index
            } else {
                lineOfBlock[block.id] = lines.count
                lines.append(block.author == .user ? Self(typed: block) : Self(typed: nil, added: [block]))
            }
        }
        return lines
    }
}

/// Jared's words in ink and the model's in gray. Clicking gray words asks for their source.
public struct NoteLine: View {
    private let line: NoteLineContent
    private let selectedBlockID: String?
    private let onSelect: (NoteBlock) -> Void
    private let onToggle: (NoteBlock, Bool) -> Void
    @LookScale private var scale

    /// - Parameters:
    ///   - selectedBlockID: The gray block whose source is showing.
    ///   - onToggle: Called when a next step is ticked or cleared.
    public init(
        _ line: NoteLineContent, selectedBlockID: String? = nil, onSelect: @escaping (NoteBlock) -> Void,
        onToggle: @escaping (NoteBlock, Bool) -> Void = { _, _ in }
    ) {
        self.line = line
        self.selectedBlockID = selectedBlockID
        self.onSelect = onSelect
        self.onToggle = onToggle
    }

    public var body: some View {
        content
            .padding(.leading, CGFloat(line.indent) * 28)
    }

    @ViewBuilder private var content: some View {
        if line.kind == .nextStep, let step = line.typed ?? line.added.first {
            let drop = 2.5 * scale
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Toggle(isOn: Binding(get: { step.isDone }, set: { onToggle(step, $0) })) {
                    EmptyView()
                }
                .toggleStyle(.lookCheckbox(spacing: 0))
                .accessibilityLabel(Text(verbatim: step.text))
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - drop }
                text
            }
        } else {
            text
        }
    }

    private var text: some View {
        // Clickable words are found from where they were drawn, because links in Text ignore line height.
        composedText
            .textStyle(style)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(line.kind == .heading ? .isHeader : [])
            .backgroundPreferenceValue(Text.LayoutKey.self) { layouts in
                if let selectedBlockID {
                    DrawnWords(blockID: selectedBlockID, layouts: layouts, style: style, scale: scale)
                        .foregroundStyle(.look(.highlight))
                }
            }
            .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
                ForEach(line.added.filter(Self.hasSource)) { block in
                    SourceButton(
                        words: DrawnWords(blockID: block.id, layouts: layouts, style: style, scale: scale),
                        label: "Show where this came from. \(block.text)"
                    ) {
                        onSelect(block)
                    }
                }
            }
    }

    private var style: LookTextStyle { isModelHeading ? .note.weight(.medium) : .note }

    private var isModelHeading: Bool { line.kind == .heading && line.typed == nil }

    private var composedText: Text {
        var text: Text?
        for piece in pieces {
            let next = Text(verbatim: piece.words)
                .foregroundStyle(.look(piece.color))
                .customAttribute(BlockMark(blockID: piece.blockID))
            text = text.map { Text("\($0) \(next)") } ?? next
        }
        return text ?? Text(verbatim: "")
    }

    struct Piece: Equatable {
        var blockID: String
        var words: String
        var color: Palette
    }

    var pieces: [Piece] {
        var pieces: [Piece] = []
        if let typed = line.typed {
            // The added period is only on screen. The typed line itself never changes.
            let words = line.added.isEmpty ? typed.text : LookFormat.ended(typed.text)
            pieces.append(Piece(blockID: typed.id, words: words, color: .ink))
        }
        for block in line.added {
            let color: Palette = block.id == selectedBlockID ? .highlightText : isModelHeading ? .ink : .gray
            pieces.append(Piece(blockID: block.id, words: Self.words(of: block), color: color))
        }
        return pieces
    }

    private static func words(of block: NoteBlock) -> String {
        guard let owner = block.owner, !owner.isEmpty, !block.text.contains(owner) else { return block.text }
        return "\(owner): \(block.text)"
    }

    static func hasSource(_ block: NoteBlock) -> Bool { !(block.segmentIDs.isEmpty && block.screenIDs.isEmpty) }
}

/// Text with the highlight behind it, such as the chosen lines of a transcript.
public struct HighlightedText: View {
    private let words: String
    private let style: LookTextStyle
    @LookScale private var scale

    public init(_ words: String, style: LookTextStyle = .transcript) {
        self.words = words
        self.style = style
    }

    public var body: some View {
        Text("\(Text(verbatim: words).customAttribute(BlockMark(blockID: "")))")
            .foregroundStyle(.look(.highlightText))
            .textStyle(style)
            .fixedSize(horizontal: false, vertical: true)
            .backgroundPreferenceValue(Text.LayoutKey.self) { layouts in
                DrawnWords(blockID: "", layouts: layouts, style: style, scale: scale)
                    .foregroundStyle(.look(.highlight))
            }
    }
}

private struct BlockMark: TextAttribute {
    let blockID: String
}

/// The area one block's words cover, as one box for each line of text.
private struct DrawnWords: View {
    let blockID: String
    let layouts: Text.LayoutKey.Value
    let style: LookTextStyle
    let scale: CGFloat

    var body: some View {
        GeometryReader { geometry in
            Path { path in path.addRects(boxes(in: geometry)) }
                .contentShape(Path { path in path.addRects(boxes(in: geometry)) })
        }
    }

    private func boxes(in geometry: GeometryProxy) -> [CGRect] {
        layouts.flatMap { anchored in
            let origin = geometry[anchored.origin]
            return anchored.layout.compactMap { (line: Text.Layout.Line) -> CGRect? in
                let runs = line.filter { $0[BlockMark.self]?.blockID == blockID }.map(\.typographicBounds)
                guard let left = runs.map(\.rect.minX).min(), let right = runs.map(\.rect.maxX).max() else {
                    return nil
                }
                let top = line.typographicBounds.origin.y - style.baseline * scale
                return CGRect(x: origin.x + left, y: origin.y + top, width: right - left, height: style.lineHeight * scale)
            }
        }
    }
}

private struct SourceButton: View {
    let words: DrawnWords
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            words.foregroundStyle(.clear)
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .accessibilityLabel(Text(verbatim: label))
    }
}
