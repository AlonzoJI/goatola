import Foundation
import GoatolaKit
import GoatolaStore

/// What an import did, or would do. Holds counts and file names only.
public struct ImportReport: Sendable, Equatable {
    public struct Problem: Sendable, Equatable {
        public var file: String
        public var reason: String
    }

    public var files = 0
    public var new = 0
    public var newWithTranscript = 0
    public var newWithSummary = 0
    public var newWithNotes = 0
    /// Imported before, and this export has a part that was missing then.
    public var filledIn = 0
    public var alreadyThere = 0
    public var problems: [Problem] = []

    public var changesAnything: Bool { new + filledIn > 0 }
}

/// Adds exported meetings to a library. It never replaces anything the library already has, so it can run
/// again after it was stopped, after a bigger export or after a note was changed in Goatola.
struct Importer {
    /// Shown as the model that wrote the note.
    static let writerName = "Granola"

    let store: SQLiteMeetingStore

    func run(_ files: [URL]) async throws -> ImportReport {
        var report = ImportReport()
        var fileOfMeeting: [String: String] = [:]
        for file in files {
            report.files += 1
            let name = file.lastPathComponent
            do {
                guard let data = try? Data(contentsOf: file) else { throw BadExport(reason: "it could not be opened") }
                let meeting = try ReadyMeeting(data)
                if let first = fileOfMeeting[meeting.id] {
                    throw BadExport(reason: "it has the same id as \(first), so it was left out")
                }
                fileOfMeeting[meeting.id] = name
                try await add(meeting, to: &report)
            } catch let problem as BadExport {
                report.problems.append(.init(file: name, reason: problem.reason))
            }
        }
        return report
    }

    private func add(_ new: ReadyMeeting, to report: inout ImportReport) async throws {
        let old = try await store.detail(new.id)
        if old == nil {
            // No audio path, so Goatola shows no play button.
            let meeting = Meeting(
                id: new.id, title: new.title, startedAt: new.startedAt, endedAt: new.endedAt, status: .finished)
            try await store.save(meeting, guests: new.guests)
        }
        let filled = try await fill(new, old)
        guard old == nil else {
            if filled { report.filledIn += 1 } else { report.alreadyThere += 1 }
            return
        }
        report.new += 1
        if !new.segments.isEmpty { report.newWithTranscript += 1 }
        if !new.raw.lines.isEmpty { report.newWithNotes += 1 }
        if !NoteDocument(granolaSummary: new.summary, typed: RawNotes()).blocks.isEmpty { report.newWithSummary += 1 }
    }

    /// Saves each part the library does not have yet. Returns false when nothing was missing.
    private func fill(_ new: ReadyMeeting, _ old: MeetingDetail?) async throws -> Bool {
        var changed = false
        if old?.segments.isEmpty ?? true, !new.segments.isEmpty {
            try await store.replaceSegments(new.segments, in: new.id)
            changed = true
        }
        var raw = old?.notes?.raw ?? RawNotes()
        if raw.lines.isEmpty, !new.raw.lines.isEmpty {
            raw = new.raw
            try await store.saveRawNotes(raw, for: new.id)
            changed = true
        }
        if old?.notes?.best == nil {
            let note = NoteDocument(granolaSummary: new.summary, typed: raw)
            if !note.blocks.isEmpty {
                try await store.saveEnhancedNote(note, provider: .compatible, model: Self.writerName, for: new.id)
                changed = true
            }
        }
        return try await settle(new) || changed
    }

    /// Last, so a run that was stopped partway is put right by the next one.
    private func settle(_ new: ReadyMeeting) async throws -> Bool {
        guard let detail = try await store.detail(new.id) else { throw StoreError.notFound(new.id) }
        var meeting = detail.meeting
        if meeting.endedAt == nil, !detail.segments.isEmpty { meeting.endedAt = new.endedAt }
        // Transcribed offers to write a note. Without a transcript there is nothing to write it from.
        if meeting.status == .finished || meeting.status == .transcribed {
            meeting.status = detail.notes?.best == nil && !detail.segments.isEmpty ? .transcribed : .finished
        }
        guard meeting != detail.meeting else { return false }
        try await store.save(meeting, guests: nil)
        return true
    }
}
