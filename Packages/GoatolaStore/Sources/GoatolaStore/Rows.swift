import Foundation
import GRDB
import GoatolaKit

extension MeetingStatus: @retroactive DatabaseValueConvertible {}
extension MyPart: @retroactive DatabaseValueConvertible {}
extension TemplatePart: @retroactive DatabaseValueConvertible {}
extension AudioSource: @retroactive DatabaseValueConvertible {}
extension ModelProvider: @retroactive DatabaseValueConvertible {}
extension SuggestionStatus: @retroactive DatabaseValueConvertible {}

/// Times as UTC text with milliseconds, the same as JavaScript's `toISOString()`.
enum Timestamp {
    private static let style = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    static func text(_ date: Date) -> String {
        // The style cuts off anything under a millisecond, so round first and land mid-millisecond.
        let milliseconds = (date.timeIntervalSince1970 * 1_000).rounded()
        return Date(timeIntervalSince1970: (milliseconds + 0.5) / 1_000).formatted(style)
    }

    static func date(_ text: String) throws -> Date {
        try style.parse(text)
    }
}

enum JSONText {
    static func encode(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    static func decode<Value: Decodable>(_ text: String) throws -> Value {
        try JSONDecoder().decode(Value.self, from: Data(text.utf8))
    }

    static func decode<Value: Decodable>(ifPresent text: String?) throws -> Value? {
        try text.map { try decode($0) }
    }
}

extension Meeting {
    init(row: Row) throws {
        self.init(
            id: row["id"], title: row["title"], startedAt: try Timestamp.date(row["started_at"]),
            endedAt: try (row["ended_at"] as String?).map(Timestamp.date), folderID: row["folder_id"],
            templateID: row["template_id"], templateVersion: row["template_version"], myPart: row["my_part"],
            calendarEventID: row["calendar_event_id"], seriesID: row["series_id"], status: row["status"],
            audioPath: row["audio_path"], exportPath: row["export_path"], exportHash: row["export_hash"],
            askStaysClosed: row["ask_stays_closed"])
    }
}

extension Segment {
    init(row: Row) {
        self.init(
            id: row["id"], meetingID: row["meeting_id"], source: row["source"], startMs: row["start_ms"],
            endMs: row["end_ms"], text: row["text"], correctedText: row["corrected_text"], rms: row["rms"])
    }

    /// Search relies on this order matching the lines it indexed.
    static func fetch(_ db: Database, meetingID: String) throws -> [Segment] {
        try Row.fetchAll(
            db.cachedStatement(sql: "SELECT * FROM segments WHERE meeting_id = ? ORDER BY start_ms, id"),
            arguments: [meetingID]
        ).map(Segment.init(row:))
    }
}

extension Screen {
    init(row: Row) {
        self.init(
            id: row["id"], meetingID: row["meeting_id"], atMs: row["at_ms"], imagePath: row["image_path"],
            text: row["text"])
    }

    /// Search relies on this order matching the lines it indexed.
    static func fetch(_ db: Database, meetingID: String) throws -> [Screen] {
        try Row.fetchAll(
            db.cachedStatement(sql: "SELECT * FROM screens WHERE meeting_id = ? ORDER BY at_ms, id"),
            arguments: [meetingID]
        ).map(Screen.init(row:))
    }
}

extension Question {
    init(row: Row) throws {
        self.init(
            id: row["id"], meetingID: row["meeting_id"], atMs: row["at_ms"], question: row["question"],
            answer: row["answer"], sources: try JSONText.decode(ifPresent: row["sources_json"]) ?? [],
            isInNotes: row["in_notes"])
    }
}

extension MeetingKind {
    /// SQL that is true for a row of `meetings` of this kind.
    var condition: String {
        switch self {
        case .meetings: "meetings.id NOT IN (SELECT meeting_id FROM videos)"
        case .videos: "meetings.id IN (SELECT meeting_id FROM videos)"
        }
    }
}

extension Video {
    init(row: Row) throws {
        let videoID: String = row["video_id"]
        self.init(
            videoID: videoID, url: URL(string: row["url"]) ?? Self.link(to: videoID), channel: row["channel"],
            lang: row["lang"])
    }

    static func fetch(_ db: Database, meetingID: String) throws -> Video? {
        try Row.fetchOne(
            db.cachedStatement(sql: "SELECT * FROM videos WHERE meeting_id = ?"), arguments: [meetingID]
        ).map(Video.init(row:))
    }
}

extension ContextVideo {
    /// In the order they were attached.
    static func fetch(_ db: Database, meetingID: String) throws -> [ContextVideo] {
        try Row.fetchAll(
            db,
            sql: """
                SELECT videos.*, meetings.title FROM context_videos
                JOIN videos ON videos.meeting_id = context_videos.video_meeting_id
                JOIN meetings ON meetings.id = videos.meeting_id
                WHERE context_videos.meeting_id = ? ORDER BY context_videos.rowid
                """,
            arguments: [meetingID]
        ).map { row in
            let id: String = row["meeting_id"]
            return ContextVideo(
                meetingID: id, title: row["title"], video: try Video(row: row),
                segments: try Segment.fetch(db, meetingID: id))
        }
    }
}

extension MeetingNotes {
    static func fetch(_ db: Database, meetingID: String) throws -> MeetingNotes? {
        try Row.fetchOne(db, sql: "SELECT * FROM notes WHERE meeting_id = ?", arguments: [meetingID]).map { row in
            MeetingNotes(
                meetingID: meetingID, raw: try JSONText.decode(row["raw_json"]),
                enhanced: try JSONText.decode(ifPresent: row["enhanced_json"]),
                edited: try JSONText.decode(ifPresent: row["edited_json"]), provider: row["provider"],
                model: row["model"], updatedAt: try Timestamp.date(row["updated_at"]))
        }
    }
}

extension TemplateVersion {
    init(row: Row) throws {
        self.init(
            templateID: row["template_id"], version: row["version"], persona: row["persona"],
            myPart: row["my_part"], sections: try JSONText.decode(row["sections_json"]),
            askLive: row["ask_live"], createdAt: try Timestamp.date(row["created_at"]))
    }

    func insert(_ db: Database) throws {
        try db.execute(
            sql: """
                INSERT INTO template_versions
                    (template_id, version, persona, my_part, sections_json, ask_live, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
            arguments: [
                templateID, version, persona, myPart, try JSONText.encode(sections), askLive,
                Timestamp.text(createdAt),
            ])
    }
}
