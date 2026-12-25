import GoatolaKit
import GoatolaLook
import GoatolaTemplates
import SwiftUI

/// One template on the left and what Goatola noticed about it on the right.
struct TemplatesScreen: View {
    @Environment(AppModel.self) private var app
    @State private var editor: TemplateEditor?
    @State private var isMaking = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let editor {
                if isMaking {
                    MakeTemplateView(editor: editor) { isMaking = false }
                } else {
                    TemplateView(editor: editor) { isMaking = true }
                }
            }
        }
        .task {
            guard editor == nil else { return }
            let new = TemplateEditor(store: app.services.store)
            editor = new
            await new.start()
        }
        .onDisappear {
            // Leaving the page keeps what was typed. Any earlier version is one click away.
            guard let editor else { return }
            Task { if await !editor.save(), let problem = editor.problem { app.notice = problem } }
        }
    }
}

private struct TemplateView: View {
    @Bindable var editor: TemplateEditor
    let make: () -> Void
    @State private var isWide = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                HStack(alignment: .top, spacing: 24) {
                    links.frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        Task { if await editor.save() { make() } }
                    } label: {
                        Text("Make one from past meetings").textStyle(.navigation).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).fixedSize()
                }
                if let problem = editor.problem { Text(verbatim: problem).textStyle(.body) }
                if let page = editor.page, let draft = Binding($editor.draft) {
                    let layout =
                        isWide
                        ? AnyLayout(HStackLayout(alignment: .top, spacing: 72)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 44))
                    layout {
                        TemplateFields(editor: editor, page: page, draft: draft)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityElement(children: .contain).accessibilityLabel("Template")
                        TemplateChanges(editor: editor, page: page)
                            .frame(width: isWide ? 340 : nil, alignment: .leading)
                            .accessibilityElement(children: .contain).accessibilityLabel("Suggested changes")
                    }
                    .id(page.template.id)
                }
            }
            .padding(EdgeInsets(top: 8, leading: 56, bottom: 40, trailing: 56))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 960 } action: { isWide = $0 }
        .safeAreaInset(edge: .bottom, spacing: 0) { if editor.isChanged { saveBar } }
    }

    private var links: some View {
        WrappingLine(spacing: 24, lineSpacing: 4) {
            ForEach(editor.templates) { template in
                let isOpen = template.id == editor.page?.template.id
                Button { Task { await editor.open(template.id) } } label: {
                    Text(verbatim: template.name).textStyle(.navigation).foregroundStyle(.look(isOpen ? .ink : .gray))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOpen ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Templates")
    }

    private var saveBar: some View {
        HStack(spacing: 8) {
            Button("Save changes") { Task { await editor.save() } }
                .buttonStyle(.look(.main, size: .regular)).keyboardShortcut("s")
            Button("Undo changes") { editor.undoChanges() }.buttonStyle(.look(.quiet, size: .regular))
            Text("The version you have now is kept.").textStyle(.detail).foregroundStyle(.look(.gray)).padding(.leading, 10)
        }
        .disabled(editor.isBusy)
        .padding(.horizontal, 56).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.look(.ground))
    }
}
