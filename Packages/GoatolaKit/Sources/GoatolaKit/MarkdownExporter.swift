import Foundation

public enum ExportResult: Sendable, Hashable {
    /// Store both values on the meeting.
    case saved(path: String, hash: String)
    /// The file changed since Goatola wrote it. Ask first, then save again with `replaceEdited`.
    case editedElsewhere(path: String)
}

public protocol MarkdownExporter: Sendable {
    /// Such as `2026-12-20 Mock product case.md`.
    func fileName(for detail: MeetingDetail) -> String
    func markdown(for detail: MeetingDetail, includeTranscript: Bool) -> String
    func save(_ detail: MeetingDetail, to folder: URL, includeTranscript: Bool, replaceEdited: Bool) async throws -> ExportResult
}
