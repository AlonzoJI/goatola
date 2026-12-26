import GoatolaAsk
import GoatolaKit
import GoatolaLook
import Observation
import SwiftUI

/// Writes finished notes again with another model. It keeps going when the page is closed.
@MainActor @Observable
final class NoteRewrites {
    static let shared = NoteRewrites()

    private(set) var running: [String: ModelProvider] = [:]
    private(set) var failures: [String: String] = [:]

    /// The store swaps the notes only after a whole new one has passed the checks. Until then nothing changes.
    func rewrite(_ id: String, with provider: ModelProvider, model: String, in app: AppModel) async {
        guard running[id] == nil, app.finisher.work[id] == nil else { return }
        running[id] = provider
        failures[id] = nil
        defer { running[id] = nil }
        let store = app.services.store
        // A video's rough notes can still be on their way to the library.
        if Video.isVideo(meetingID: id), await !app.saveRoughDraft(id) {
            failures[id] = "Your rough notes could not be saved, so the note was not rewritten. Check that this Mac has free space, then try again."
            return
        }
        guard !model.isEmpty else {
            failures[id] = "Choose a model for \(provider.displayName) in Settings, then try again."
            return
        }
        do {
            guard let detail = try await store.detail(id) else { throw StoreError.notFound(id) }
            guard RewriteRules.canRewrite(detail) else {
                failures[id] = "There is no transcript and nothing you typed, so there is nothing to write from."
                return
            }
            guard let writer = app.services.writer(provider, app.settings.compatibleURL) else {
                failures[id] = "Enter the address of the other model in Settings, then try again."
                return
            }
            var template = detail.template
            if template == nil { template = try await store.templateVersions(Recording.defaultTemplateID).first }
            guard let template else {
                failures[id] = "The template for this meeting is missing."
                return
            }
            let request = NoteRequest(
                detail, template: template, files: try await store.templateFiles(template.templateID))
            let note = detail.addingAnswers(to: try await writer.write(request, model: model))
            try await store.saveEnhancedNote(note, provider: provider, model: model, for: id)
        } catch {
            failures[id] = Finisher.words(for: error, provider: provider) + " The note you have is unchanged."
            return
        }
        if app.settings.savesEveryMeeting, app.settings.obsidianFolder != nil { await app.finisher.export(id) }
    }

    func dismissFailure(_ id: String) { failures[id] = nil }
}

extension AppModel {
    /// Returns true when everything typed about a video is in the library.
    func saveRoughDraft(_ id: String) async -> Bool {
        let draft = roughDraft(for: id)
        // Typing can go on during a save.
        while await !draft.saveNow() { if draft.couldNotSave { return false } }
        return true
    }
}

/// Picks the model and says what will be lost.
struct RewritePanel: View {
    let notes: MeetingNotes
    let onRewrite: (ModelProvider, String) -> Void
    let onCancel: () -> Void

    @Environment(AppModel.self) private var app
    @State private var provider: ModelProvider?
    @State private var model = ""
    @State private var ready: Set<ModelProvider> = []
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Rewrite with another model").textStyle(.row).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 14) {
                ForEach(ModelProvider.allCases, id: \.self) { choice in
                    RadioButton(isSelected: provider == choice, spacing: 14) { pick(choice) } label: {
                        ProviderLabel(provider: choice, detail: detail(choice))
                    }
                    .disabled(!ready.contains(choice))
                    .opacity(ready.contains(choice) ? 1 : 0.5)
                }
            }
            if let provider {
                ModelChooser(provider: provider, model: $model).id(provider)
            } else {
                SettingsLink { Text("Open Settings") }.buttonStyle(.look(.quiet, size: .regular))
            }
            if let warning = RewriteRules.warning(for: notes) {
                Text(warning).textStyle(.body).fixedSize(horizontal: false, vertical: true)
            }
            if let problem { Text(problem).textStyle(.body).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 8) {
                Button(notes.edited == nil ? "Rewrite the note" : "Rewrite and lose my edits") {
                    if let provider { onRewrite(provider, model.trimmingCharacters(in: .whitespaces)) }
                }
                .buttonStyle(.look(.main, size: .regular))
                .disabled(provider == nil || model.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Cancel", action: onCancel)
                    .buttonStyle(.look(.quiet, size: .regular)).keyboardShortcut(.cancelAction)
            }
        }
        .foregroundStyle(.look(.ink))
        .padding(28)
        .frame(width: 440, alignment: .leading)
        .background(.look(.ground))
        .onAppear {
            do {
                ready = try app.readyProviders()
            } catch { problem = error.localizedDescription }
            let others = ModelProvider.allCases.filter { ready.contains($0) && $0 != notes.provider }
            if let first = others.first ?? ready.first { pick(first) }
        }
    }

    private func pick(_ choice: ModelProvider) {
        provider = choice
        model = app.settings.model(for: choice)
    }

    private func detail(_ choice: ModelProvider) -> String {
        guard ready.contains(choice) else {
            return choice == .compatible ? "Add its address in Settings to use it" : "Add an API key in Settings to use it"
        }
        if choice == notes.provider, let model = notes.model { return "Wrote this note with \(model)" }
        return app.modelWords(for: choice)
    }
}
