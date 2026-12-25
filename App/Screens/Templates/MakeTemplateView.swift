import GoatolaKit
import GoatolaLook
import GoatolaTemplates
import SwiftUI

/// Pick notes, look at what they have in common, then save it as a new template.
struct MakeTemplateView: View {
    let editor: TemplateEditor
    let close: () -> Void
    @State private var meetings: [MeetingRow]?
    @State private var picked: Set<String> = []
    @State private var draft: TemplateVersion?
    @State private var name = ""
    @State private var problem: String?
    @State private var isWorking = false
    @FocusState private var isNaming: Bool
    @LookScale private var scale

    private var typedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isNameTaken: Bool {
        editor.templates.contains { $0.name.localizedCaseInsensitiveCompare(typedName) == .orderedSame }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if let draft { result(draft) } else { choices }
            }
            .padding(EdgeInsets(top: 34, leading: 56, bottom: 40, trailing: 56))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { buttons }
        .onExitCommand(perform: close)
        .task {
            do { meetings = try await editor.desk.meetingsToLearnFrom() } catch {
                meetings = []
                problem = RecentMeetings.failure
            }
        }
    }

    // MARK: Picking

    @ViewBuilder private var choices: some View {
        TwoToneHeadline("Make one from past meetings.", detail: "Pick notes that are laid out the way you like.")
            .frame(maxWidth: 760, alignment: .leading)
        Text("Goatola copies their headings and how long they are. Names and anything said in a meeting stay out of it.")
            .textStyle(.body).foregroundStyle(.look(.gray))
        if let meetings, meetings.isEmpty, problem == nil {
            Text("Meetings with a finished note show up here.").textStyle(.body)
        } else if let meetings {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(meetings) { row in
                    HStack(spacing: 20) {
                        Toggle(isOn: Binding { picked.contains(row.id) } set: { _ in toggle(row.id) }) { EmptyView() }
                            .toggleStyle(.lookCheckbox(spacing: 0)).accessibilityLabel(Text(verbatim: row.meeting.title))
                        MeetingLine(row) { toggle(row.id) }.lineLimit(2)
                    }
                }
            }
        }
    }

    private func toggle(_ id: String) {
        problem = nil
        if picked.remove(id) == nil { picked.insert(id) }
    }

    // MARK: The result

    @ViewBuilder private func result(_ draft: TemplateVersion) -> some View {
        TwoToneHeadline("Here is what they share.", detail: "You can change any of it after you save.")
            .frame(maxWidth: 640, alignment: .leading)
        group("Name") {
            TextField("Name", text: $name, prompt: Text("Such as weekly casing"))
                .textFieldStyle(.plain).textStyle(.control)
                .focused($isNaming)
                .onSubmit(save)
                .padding(.horizontal, 18).frame(minHeight: 44 * scale).frame(maxWidth: 380)
                .background(Capsule().fill(.look(.quietButton)))
            if isNameTaken { Text("You already have a template with that name.").textStyle(.detail) }
        }
        group("Take notes as") { Text(verbatim: draft.persona).textStyle(.roughNote) }
        group("Write these sections") {
            ForEach(draft.sections) { section in
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: section.title).textStyle(.roughNote)
                    if !section.instructions.isEmpty {
                        Text(verbatim: section.instructions).textStyle(.body).foregroundStyle(.look(.gray))
                    }
                }
            }
        }
    }

    private func group(_ name: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name).textStyle(.label).foregroundStyle(.look(.gray)).accessibilityAddTraits(.isHeader)
            content()
        }
    }

    // MARK: Buttons

    private var buttons: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let problem = problem ?? editor.problem { Text(verbatim: problem).textStyle(.body) }
            HStack(spacing: 8) {
                if draft == nil {
                    Button("Make a template", action: make).buttonStyle(.look(.main, size: .regular)).disabled(picked.isEmpty || isWorking)
                } else {
                    Button("Save template", action: save).buttonStyle(.look(.main, size: .regular))
                        .disabled(typedName.isEmpty || isNameTaken || isWorking)
                    Button("Pick other notes") { draft = nil }.buttonStyle(.look(.quiet, size: .regular))
                }
                Button("Cancel", action: close).buttonStyle(.look(.quiet, size: .regular))
                if draft == nil, !picked.isEmpty {
                    Text(picked.count == 1 ? "1 note picked" : "\(picked.count) notes picked")
                        .textStyle(.detail).foregroundStyle(.look(.gray)).padding(.leading, 10)
                }
            }
        }
        .padding(.horizontal, 56).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.look(.ground))
    }

    private func make() {
        Task {
            isWorking = true
            defer { isWorking = false }
            problem = nil
            do {
                draft = try await editor.desk.draft(from: (meetings ?? []).map(\.id).filter(picked.contains))
                isNaming = true
            } catch TemplateLearnerError.nothingShared {
                problem = "These notes have no headings in common that Goatola can use. Pick notes with headings such as strengths or next steps."
            } catch {
                problem = RecentMeetings.failure
            }
        }
    }

    private func save() {
        guard let draft, !typedName.isEmpty, !isNameTaken, !isWorking else { return }
        Task {
            isWorking = true
            defer { isWorking = false }
            if await editor.create(draft, named: typedName) { close() }
        }
    }
}
