import GoatolaKit
import GoatolaLook
import SwiftUI

/// The note as text fields, one for each piece. Return adds a line and an emptied line goes away.
struct NoteEditor: View {
    let title: String
    let draft: NoteDraft
    @FocusState private var focus: String?
    @LookScale private var scale

    private static let summaryID = "summary"

    var body: some View {
        if let note = draft.note {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 0) {
                    TwoToneHeadline(title)
                    TextField("Summary", text: summary, prompt: Text(verbatim: ""), axis: .vertical)
                        .textStyle(.headline).foregroundStyle(.look(.headlineGray))
                        .focused($focus, equals: Self.summaryID)
                        .accessibilityLabel("Summary")
                }
                .frame(maxWidth: 640, alignment: .leading)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(NoteLineContent.lines(in: note)) { line in
                        VStack(alignment: .leading, spacing: 2) {
                            if let typed = line.typed { field(typed) }
                            ForEach(line.added) { field($0) }
                        }
                        .padding(.leading, CGFloat(line.indent) * 28)
                        .padding(.top, line.kind == .heading ? 16 : 0)
                    }
                }
                .frame(maxWidth: 660, alignment: .leading)
            }
            .textFieldStyle(.plain)
            .task { focus = note.blocks.first?.id ?? Self.summaryID }
        }
    }

    private func field(_ block: NoteBlock) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            if block.kind == .nextStep {
                let drop = 2.5 * scale
                Toggle(isOn: Binding(get: { block.isDone }, set: { draft.setDone($0, block.id) })) { EmptyView() }
                    .toggleStyle(.lookCheckbox(spacing: 0))
                    .accessibilityLabel(Text(verbatim: block.text))
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - drop }
            }
            if let owner = block.owner, !owner.isEmpty, !block.text.contains(owner) {
                Text(verbatim: "\(owner):").textStyle(.note).foregroundStyle(.look(.gray))
            }
            TextField(
                block.author == .user ? "Your words" : "Added words",
                text: Binding(get: { block.text }, set: { draft.setText($0, of: block.id) }),
                prompt: Text(block.author == .user ? "New line" : ""), axis: .vertical
            )
            .textStyle(block.kind == .heading && block.author == .ai ? .note.weight(.medium) : .note)
            .foregroundStyle(.look(block.author == .user || block.kind == .heading ? .ink : .gray))
            .focused($focus, equals: block.id)
            .accessibilityLabel(block.author == .user ? "Your words" : "Added words")
            .onKeyPress(.return) {
                // A submit would throw away keys typed just before it, so the field gets a moment to hand them over.
                Task {
                    try? await Task.sleep(for: .milliseconds(30))
                    if let new = draft.addLine(after: block.id) { focus = new }
                }
                return .handled
            }
        }
    }

    private var summary: Binding<String> {
        Binding { draft.note?.summary ?? "" } set: { text in draft.change { $0.summary = text } }
    }
}
