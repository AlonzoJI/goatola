import Foundation
import GoatolaKit
import GoatolaTemplates
import Observation

/// The template on screen and the changes to it that are not saved yet.
@MainActor @Observable
final class TemplateEditor {
    private(set) var templates: [Template] = []
    private(set) var page: TemplatePage?
    /// What the fields show. It becomes a version when it is saved.
    var draft: TemplateVersion?
    private(set) var isBusy = false
    /// What went wrong, in words for the screen.
    var problem: String?

    let desk: TemplateDesk

    private let store: any MeetingStore

    init(store: any MeetingStore) {
        self.store = store
        desk = TemplateDesk(store: store)
    }

    var isChanged: Bool {
        guard let draft, let current = page?.current else { return false }
        return draft.tidied != current
    }

    func start() async {
        await run("Your templates could not be read. Quit Goatola and open it again.") {
            self.templates = try await self.desk.templates()
            if let first = self.templates.first { try await self.show(first.id) }
        }
    }

    func open(_ templateID: String) async {
        guard templateID != page?.template.id else { return }
        guard await save() else { return }
        await run("That template could not be opened. Try again.") {
            self.templates = try await self.desk.templates()
            try await self.show(templateID)
        }
    }

    private func show(_ templateID: String) async throws {
        let page = try await desk.page(for: templateID)
        self.page = page
        draft = page.current
    }

    private func refresh() async throws {
        if let id = page?.template.id { try await show(id) }
    }

    // MARK: Changes

    func undoChanges() { draft = page?.current }

    /// Returns true when nothing is left to save.
    @discardableResult
    func save() async -> Bool {
        // Leaving the page while something else is being saved must not drop what was typed.
        while isBusy { try? await Task.sleep(for: .milliseconds(20)) }
        guard isChanged, let draft else { return true }
        return await run(Self.saveFailure) {
            try await self.desk.save(draft)
            try await self.refresh()
        }
    }

    func restore(_ version: TemplateVersion) async {
        await run(Self.saveFailure) {
            // What is on screen becomes a version first, so going back never loses it.
            if self.isChanged, let draft = self.draft { try await self.desk.save(draft) }
            try await self.desk.restore(version)
            try await self.refresh()
        }
    }

    func accept(_ change: SuggestedChange) async {
        await run(Self.saveFailure) {
            if self.isChanged, let draft = self.draft { try await self.desk.save(draft) }
            try await self.desk.accept(change.suggestion)
            try await self.refresh()
        }
    }

    func refuse(_ change: SuggestedChange) async {
        await keepingDraft { try await self.desk.refuse(change.suggestion) }
    }

    // MARK: Files

    func addFile(_ url: URL) async {
        guard let id = page?.template.id else { return }
        let name = url.lastPathComponent
        let result = await Task.detached { () -> Result<ContextFile, ContextFileError> in
            do throws(ContextFileError) { return .success(try ContextFile(reading: url)) } catch { return .failure(error) }
        }.value
        switch result {
        case .success(let file): await keepingDraft { try await self.desk.addFile(file, to: id) }
        case .failure(.unreadable): problem = "\(name) could not be read. Try a text, PDF or Word file."
        case .failure(.noText): problem = "\(name) has no text in it. If it is a scan, save a version with real text first."
        case .failure(.tooLong): problem = "\(name) is too long. Files can be about 40 pages, because every note reads them again."
        }
    }

    /// Keeps a copy of the transcript as one of the template's files, so it stays when the video is deleted.
    func addVideo(_ meetingID: String) async {
        guard let id = page?.template.id else { return }
        await keepingDraft {
            guard let video = try await self.store.detail(meetingID)?.asContextVideo else { throw StoreError.notFound(meetingID) }
            try await self.desk.addFile(ContextFile(video: video), to: id)
        }
    }

    func removeFile(named name: String) async {
        guard let id = page?.template.id else { return }
        await keepingDraft { try await self.desk.removeFile(named: name, from: id) }
    }

    /// For changes that add no version, so half-typed words stay where they are.
    private func keepingDraft(_ body: @escaping () async throws -> Void) async {
        await run(Self.saveFailure) {
            try await body()
            let draft = self.isChanged ? self.draft : nil
            try await self.refresh()
            if let draft { self.draft = draft }
        }
    }

    // MARK: Making one

    func create(_ version: TemplateVersion, named name: String) async -> Bool {
        await run(Self.saveFailure) {
            let made = try await self.desk.create(version, named: name)
            self.templates = try await self.desk.templates()
            try await self.show(made.id)
        }
    }

    private static let saveFailure = "Goatola could not save to its library. Check that this Mac has free space, then try again."

    @discardableResult
    private func run(_ failure: String, _ body: () async throws -> Void) async -> Bool {
        guard !isBusy else { return false }
        isBusy = true
        defer { isBusy = false }
        problem = nil
        do {
            try await body()
            return true
        } catch {
            if !(error is CancellationError) { problem = failure }
            return false
        }
    }
}

extension ContextFile {
    /// Named after the video. The times are left out, because a template's file is never cited.
    init(video: ContextVideo) {
        self.init(
            name: video.title,
            text: (["A video from the channel \(video.video.channel)", ""] + video.segments.map(\.bestText)).joined(separator: "\n"))
    }
}
