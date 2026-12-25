import Foundation
import GoatolaAsk
import GoatolaKit
import Observation

/// Everything that happens to a meeting after it stops: the last words, the note and the Markdown file.
@MainActor @Observable
final class Finisher {
    enum Work: Hashable { case transcribing, writing }
    enum Export: Hashable {
        case saved(path: String)
        case editedElsewhere(path: String)
        case failed(String)
    }

    private(set) var work: [String: Work] = [:]
    /// Why the last try failed, in words for the screen. Gone after a relaunch, unlike the meeting's status.
    private(set) var failures: [String: String] = [:]
    /// Meetings whose transcript waits for the speech model, so the screen can offer Setup.
    private(set) var needsSpeechModel: Set<String> = []
    private(set) var exports: [String: Export] = [:]

    private let services: Services
    private let editor: MeetingEditor
    private let settings: AppSettings
    /// Kept until every typed line is saved.
    private var unsaved: [String: Recording] = [:]

    init(services: Services, editor: MeetingEditor, settings: AppSettings) {
        self.services = services
        self.editor = editor
        self.settings = settings
    }

    /// False when something typed is still only in memory.
    func saveEverything() async -> Bool {
        for recording in unsaved.values { try? await recording.saveEverything() }
        return !hasUnsavedWork
    }

    var hasUnsavedWork: Bool { unsaved.values.contains(where: \.hasUnsavedWork) }

    /// Holds on to a recording that has stopped until everything in it is saved.
    func keep(_ recording: Recording) { unsaved[recording.id] = recording }

    // MARK: Transcript

    /// Call after `Recording.stop()`.
    func finish(_ recording: Recording) async {
        let id = recording.id
        work[id] = .transcribing
        keep(recording)
        await recording.heardEverything()
        work[id] = nil
        if recording.needsTranscript { return await transcribe(id, thenWrite: true) }
        do {
            try await recording.saveEverything()
            try await editor.change(id) { $0.status = .transcribed }
        } catch {
            failures[id] = Self.saveFailure
            return
        }
        await write(id)
    }

    /// Writes the transcript again from the audio files, for a meeting that was cut off.
    func transcribe(_ id: String, thenWrite: Bool) async {
        guard work[id] == nil else { return }
        work[id] = .transcribing
        failures[id] = nil
        needsSpeechModel.remove(id)
        do {
            try await unsaved[id]?.saveEverything()
            guard let detail = try await services.store.detail(id) else { throw StoreError.notFound(id) }
            var heard: [HeardSegment] = []
            do {
                let folder = URL(filePath: detail.meeting.audioPath ?? "", directoryHint: .isDirectory)
                for try await event in services.recorder.finishTranscript(in: folder) {
                    if case .segment(let segment) = event, segment.isFinal, !segment.text.isEmpty {
                        heard.append(segment)
                    }
                }
            } catch CocoaError.fileNoSuchFile {
                // The audio is gone, so what was saved during the meeting is all there will ever be.
                heard = []
            }
            // Never trade words that were saved for none.
            if !heard.isEmpty { try await services.store.replaceSegments(heard, in: id) }
            let lastMs = max(heard.map(\.endMs).max() ?? 0, detail.segments.map(\.endMs).max() ?? 0)
            try await editor.change(id) {
                $0.status = .transcribed
                $0.endedAt = $0.endedAt ?? $0.startedAt.addingTimeInterval(Double(lastMs) / 1_000)
            }
        } catch {
            if case RecorderFailure.code(.modelUnavailable) = error { needsSpeechModel.insert(id) }
            failures[id] =
                switch error {
                case RecorderFailure.code(.modelUnavailable):
                    "The speech model is not on this Mac yet. Get it in Setup, then try again. The recording is safe."
                default: "The transcript could not be finished. The recording is safe, so you can try again."
                }
            work[id] = nil
            return
        }
        work[id] = nil
        if thenWrite { await write(id) }
    }

    // MARK: Note

    /// Sends one request. Whatever goes wrong, the typed lines, the transcript and any earlier note stay.
    func write(_ id: String) async {
        guard work[id] == nil else { return }
        work[id] = .writing
        failures[id] = nil
        defer { work[id] = nil }
        let provider = settings.provider
        let model = settings.model(for: provider)
        do {
            try await unsaved[id]?.saveEverything()
            unsaved[id] = nil
            guard let detail = try await services.store.detail(id) else { throw StoreError.notFound(id) }
            guard let writer = services.writer(provider, settings.compatibleURL) else { throw Problem.noAddress }
            guard !model.isEmpty else { throw Problem.noModel(provider) }
            guard let template = try await template(for: detail) else { throw Problem.noTemplate }
            let request = NoteRequest(
                title: detail.meeting.title, startedAt: detail.meeting.startedAt, guests: detail.guests,
                raw: detail.notes?.raw ?? RawNotes(), segments: detail.segments, screens: detail.screens,
                template: template, files: try await services.store.templateFiles(template.templateID),
                myPart: detail.meeting.myPart)
            try await editor.change(id) { $0.status = .writing }
            let note = detail.addingAnswers(to: try await writer.write(request, model: model))
            try await services.store.saveEnhancedNote(note, provider: provider, model: model, for: id)
            try await editor.change(id) { $0.status = .finished }
        } catch {
            failures[id] = Self.words(for: error, provider: provider)
            _ = try? await editor.change(id) { $0.status = .noteFailed }
            return
        }
        if settings.savesEveryMeeting, settings.obsidianFolder != nil { await export(id) }
    }

    private func template(for detail: MeetingDetail) async throws -> TemplateVersion? {
        if let template = detail.template { return template }
        return try await services.store.templateVersions(Recording.defaultTemplateID).first
    }

    private enum Problem: Error {
        case noAddress
        case noModel(ModelProvider)
        case noTemplate
    }

    private static let saveFailure = "Goatola could not save to its library. Check that this Mac has free space, then try again."

    static func words(for error: any Error, provider: ModelProvider) -> String {
        let name = provider == .compatible ? "The model" : provider.displayName
        return switch error {
        case Problem.noAddress: "Enter the address of the other model in Settings, then try again."
        case Problem.noModel(let provider): "Choose a model for \(provider.displayName) in Settings, then try again."
        case Problem.noTemplate: "The template for this meeting is missing."
        case StoreError.emptyNote: "The new note was empty, so it was not saved."
        case let error as NoteWriterError:
            switch error {
            case .missingKey: "Add your \(provider.displayName) API key in Settings, then try again."
            case .refusedKey: "\(name) did not accept the API key. Check it in Settings, then try again."
            case .noCredit: "\(name) says there is no credit left. Add some to your account, then try again."
            case .rateLimited: "\(name) is getting too many requests. Wait a minute, then try again."
            case .offline: "\(name) could not be reached. Check your connection, then try again."
            case .timedOut: "\(name) took too long to answer. Try again."
            case .badReply(let reason): "The note did not pass Goatola’s checks, so it was not saved. \(reason)"
            case .server(let status): "\(name) did not answer as expected (\(status)). Try again."
            }
        default: saveFailure
        }
    }

    // MARK: Markdown

    /// Asks before replacing a file that was edited in Obsidian: call again with `replaceEdited`.
    func export(_ id: String, replaceEdited: Bool = false) async {
        guard let folder = settings.obsidianFolder else { return }
        do {
            guard let detail = try await services.store.detail(id) else { throw StoreError.notFound(id) }
            let result = try await services.exporter.save(
                detail, to: folder, includeTranscript: settings.includesTranscript, replaceEdited: replaceEdited)
            switch result {
            case .saved(let path, let hash):
                try await editor.change(id) {
                    $0.exportPath = path
                    $0.exportHash = hash
                }
                exports[id] = .saved(path: path)
            case .editedElsewhere(let path): exports[id] = .editedElsewhere(path: path)
            }
        } catch {
            exports[id] = .failed("The file could not be saved. Check that the folder in Settings still exists.")
        }
    }

    func keepEditedFile(_ id: String) { exports[id] = nil }
}
