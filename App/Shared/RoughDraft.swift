import GoatolaKit
import Observation

/// What Jared types about a video. A live meeting keeps its notes in `Recording` instead.
/// `AppModel` holds on to it, so leaving the page or quitting loses nothing.
@MainActor @Observable
final class RoughDraft {
    /// Saved about half a second after each change.
    var text = "" {
        didSet { if text != oldValue, !isLoading { saveSoon() } }
    }
    /// False until the library's notes are here. Nothing can be typed over them before that.
    private(set) var isLoaded = false
    private(set) var isUnsaved = false
    private(set) var couldNotSave = false

    private let id: String
    private let store: any MeetingStore
    private var raw = RawNotes()
    private var isLoading = false
    private var saving: Task<Void, Never>?

    init(id: String, store: any MeetingStore) {
        self.id = id
        self.store = store
    }

    /// Call when the page opens. Does nothing the second time.
    func load() async throws {
        guard !isLoaded, let detail = try await store.detail(id), !isLoaded else { return }
        raw = detail.notes?.raw ?? RawNotes()
        isLoading = true
        text = RoughNotes.text(of: raw)
        isLoading = false
        isLoaded = true
    }

    private func saveSoon() {
        guard isLoaded else { return }
        isUnsaved = true
        guard saving == nil else { return }
        saving = Task {
            while isUnsaved {
                try? await Task.sleep(for: .milliseconds(500))
                if await !saveNow() { try? await Task.sleep(for: .seconds(2)) }
            }
            saving = nil
        }
    }

    /// Returns true when everything typed is in the library. Call it before writing the note.
    @discardableResult
    func saveNow() async -> Bool {
        guard isUnsaved else { return true }
        let current = text
        raw = RoughNotes.lines(in: current, replacing: raw)
        do {
            try await store.saveRawNotes(raw, for: id)
            isUnsaved = text != current
            couldNotSave = false
            return !isUnsaved
        } catch {
            couldNotSave = true
            return false
        }
    }
}
