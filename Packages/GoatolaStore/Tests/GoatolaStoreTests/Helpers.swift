import Foundation
import GoatolaKit

@testable import GoatolaStore

/// A store in its own temporary folder.
func makeStore() throws -> SQLiteMeetingStore {
    try SQLiteMeetingStore(folder: temporaryFolder())
}

func temporaryFolder() -> StoreFolder {
    StoreFolder(root: .temporaryDirectory.appending(path: "goatola-store-\(UUID().uuidString)"))
}

func heard(_ text: String, at ms: Int = 0, source: AudioSource = .mic) -> HeardSegment {
    HeardSegment(source: source, startMs: ms, endMs: ms + 900, text: text, isFinal: true, rms: 0.05)
}

func write(_ text: String, to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url)
}

func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

extension SQLiteMeetingStore {
    /// Saves a sample meeting the way the app would, one call at a time.
    @discardableResult
    func add(_ detail: MeetingDetail) async throws -> MeetingDetail {
        if let folder = detail.folder { try await saveFolder(folder) }
        try await save(detail.meeting, guests: detail.guests)
        for segment in detail.segments {
            try await append(
                HeardSegment(
                    source: segment.source, startMs: segment.startMs, endMs: segment.endMs, text: segment.text,
                    isFinal: true, rms: segment.rms), to: detail.id)
        }
        for screen in detail.screens {
            try await addScreen(
                CapturedScreen(atMs: screen.atMs, imagePath: screen.imagePath ?? "", text: screen.text), to: detail.id)
        }
        if let notes = detail.notes {
            try await saveRawNotes(notes.raw, for: detail.id)
            if let enhanced = notes.enhanced, let provider = notes.provider, let model = notes.model {
                try await saveEnhancedNote(enhanced, provider: provider, model: model, for: detail.id)
            }
        }
        guard let saved = try await self.detail(detail.id) else { throw StoreError.notFound(detail.id) }
        return saved
    }
}
