import AppKit
import GoatolaKit
import GoatolaLook
import GoatolaTemplates
import SwiftUI

/// The four parts of a template, each edited in place.
struct TemplateFields: View {
    let editor: TemplateEditor
    let page: TemplatePage
    @Binding var draft: TemplateVersion
    @State private var isEditingSections = false
    @State private var isChoosingVideo = false
    @FocusState private var isTypingPersona: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            TwoToneHeadline(page.template.name, detail: detail).frame(maxWidth: 620, alignment: .leading)
            group("Take notes as") {
                TextField("Take notes as", text: $draft.persona, prompt: Text("Such as a student who will study from these notes"), axis: .vertical)
                    .textFieldStyle(.plain).textStyle(.roughNote)
                    .focused($isTypingPersona)
                    .padding(10)
                    .background { if isTypingPersona { RoundedRectangle(cornerRadius: 8).fill(.look(.quietButton)) } }
                    .padding(-10)
            }
            .frame(maxWidth: 580, alignment: .leading)
            group("My part in it") {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 26) { parts }
                    VStack(alignment: .leading, spacing: 12) { parts }
                }
                .padding(.vertical, 6)
            }
            sections.frame(maxWidth: 600, alignment: .leading)
            group("Read this first") { files }
        }
    }

    private var detail: String {
        switch page.noteCount {
        case 0: "No notes to learn from yet."
        case 1: "Shaped by 1\u{a0}note so far."
        case let count: "Shaped by your last \(count) \(page.folderName?.insideASentence ?? "notes")."
        }
    }

    private func group(_ name: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            label(name)
            content()
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
    }

    private func label(_ name: String) -> some View {
        Text(name).textStyle(.label).foregroundStyle(.look(.gray)).accessibilityAddTraits(.isHeader)
    }

    // MARK: Part

    @ViewBuilder private var parts: some View {
        part("Interviewer", .interviewer)
        part("Candidate", .candidate)
        part("Ask me each time", .askEachTime)
        // Interview templates have no use for this one.
        if draft.myPart == .none || page.versions.contains(where: { $0.myPart == .none }) { part("No interview", .none) }
    }

    private func part(_ name: String, _ part: TemplatePart) -> some View {
        RadioButton(isSelected: draft.myPart == part, spacing: 11) { draft.myPart = part } label: {
            Text(name).textStyle(.control).fixedSize()
        }
    }

    // MARK: Sections

    private var sections: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) {
                label("Write these sections")
                Button {
                    isEditingSections.toggle()
                } label: {
                    Text(isEditingSections ? "Done" : "Edit").textStyle(.label).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isEditingSections ? "Done editing sections" : "Edit sections")
            }
            if isEditingSections {
                SectionRows(sections: $draft.sections)
            } else {
                Text(verbatim: sentence).textStyle(.roughNote).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var sentence: String {
        let titles = draft.tidied.sections.map(\.title)
        guard let first = titles.first else { return "None yet" }
        return ([first] + titles.dropFirst().map(\.insideASentence)).inASentence
    }

    // MARK: Files

    private var files: some View {
        WrappingLine(spacing: 18, lineSpacing: 8) {
            ForEach(page.files, id: \.name) { FileButton(file: $0, editor: editor) }
            Button("Add a file") { if let url = pickFile() { Task { await editor.addFile(url) } } }
                .buttonStyle(.look(.quiet, size: .regular)).disabled(editor.isBusy)
            Button("Add a video") { isChoosingVideo = true }
                .buttonStyle(.look(.quiet, size: .regular)).disabled(editor.isBusy)
                .popover(isPresented: $isChoosingVideo, arrowEdge: .bottom) { videos }
        }
    }

    private var videos: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Every meeting with this template will use the video’s transcript. It adds about 3 cents to each note for every hour of video.")
                .textStyle(.body).fixedSize(horizontal: false, vertical: true)
            VideoChoices { video in
                isChoosingVideo = false
                Task { await editor.addVideo(video.id) }
            }
        }
        .padding(24).frame(width: 380)
        .foregroundStyle(.look(.ink)).background(.look(.ground))
    }

    private func pickFile() -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ContextFile.types
        panel.prompt = "Add"
        panel.message = "Pick a rubric, a job description or anything else to read before each note. Its text goes to the model that writes your notes."
        return panel.runModal() == .OK ? panel.url : nil
    }
}

/// A file's name. Clicking it shows the text Goatola kept and a way to remove it.
private struct FileButton: View {
    let file: TemplateFile
    let editor: TemplateEditor
    @State private var isOpen = false

    var body: some View {
        Button { isOpen = true } label: { Text(verbatim: file.name).textStyle(.control).lineLimit(1).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .help("Read or remove this file")
            .popover(isPresented: $isOpen, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 16) {
                    ScrollView {
                        Text(verbatim: file.text).textStyle(.body).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 260)
                    Button("Remove from this template") {
                        isOpen = false
                        Task { await editor.removeFile(named: file.name) }
                    }
                    .buttonStyle(.look(.quiet, size: .regular))
                }
                .padding(24).frame(width: 380)
                .foregroundStyle(.look(.ink)).background(.look(.ground))
            }
    }
}

/// Each section as a row of fields, in the order they are written.
private struct SectionRows: View {
    @Binding var sections: [TemplateSection]
    @FocusState private var focus: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach($sections) { $section in
                let index = sections.firstIndex { $0.id == section.id } ?? 0
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        TextField("Section name", text: $section.title, prompt: Text("Section name"))
                            .textStyle(.roughNote).focused($focus, equals: section.id)
                        TextField(
                            "What to write", text: $section.instructions,
                            prompt: Text("What to write").foregroundStyle(.look(.headlineGray)), axis: .vertical)
                            .textStyle(.body).foregroundStyle(.look(.gray))
                    }
                    .textFieldStyle(.plain)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 4) {
                        IconButton("arrow.up", "Move \(section.title) up") { sections.swapAt(index, index - 1) }.disabled(index == 0)
                        IconButton("arrow.down", "Move \(section.title) down") { sections.swapAt(index, index + 1) }
                            .disabled(index >= sections.count - 1)
                        IconButton("xmark", "Remove \(section.title)") { sections.removeAll { $0.id == section.id } }
                    }
                }
            }
            Button("Add a section") {
                let new = TemplateSection(title: "")
                sections.append(new)
                focus = new.id
            }
            .buttonStyle(.look(.quiet, size: .regular))
        }
        .padding(.top, 6)
    }
}

private struct IconButton: View {
    let name: String
    let words: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    init(_ name: String, _ words: String, action: @escaping () -> Void) {
        self.name = name
        self.words = words
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 13, weight: .medium)).foregroundStyle(.look(.ink))
                .frame(width: 30, height: 30).contentShape(Rectangle())
                .opacity(isEnabled ? 1 : 0.3)
        }
        .buttonStyle(.plain)
        .help(words).accessibilityLabel(words)
    }
}

/// Lays views out like words, centered on each line.
struct WrappingLine: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = lines(subviews, in: proposal.width ?? .infinity)
        return CGSize(
            width: lines.map(\.width).max() ?? 0,
            height: lines.map(\.height).reduce(0, +) + CGFloat(max(0, lines.count - 1)) * lineSpacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in lines(subviews, in: bounds.width) {
            var x = bounds.minX
            for (index, size) in line.items {
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (line.height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += line.height + lineSpacing
        }
    }

    private struct Line {
        var items: [(Int, CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func lines(_ subviews: Subviews, in width: CGFloat) -> [Line] {
        var lines = [Line()]
        for (index, view) in subviews.enumerated() {
            var size = view.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            let end = lines[lines.count - 1].items.isEmpty ? 0 : lines[lines.count - 1].width + spacing
            if end > 0, end + size.width > width + 0.5 { lines.append(Line()) }
            let start = lines[lines.count - 1].items.isEmpty ? 0 : lines[lines.count - 1].width + spacing
            lines[lines.count - 1].items.append((index, size))
            lines[lines.count - 1].width = start + size.width
            lines[lines.count - 1].height = max(lines[lines.count - 1].height, size.height)
        }
        return lines
    }
}
