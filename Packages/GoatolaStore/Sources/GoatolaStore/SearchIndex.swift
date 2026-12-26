import Foundation
import GRDB
import GoatolaKit

/// Full-text search over one row per meeting.
///
/// Each note block, segment and screen is one line of its column, in the order it is read back.
/// That lets a match on line 12 of `transcript` lead to the 12th segment and its time.
enum SearchIndex {
    /// Run this in the same transaction as any change to what a meeting says.
    static func update(_ db: Database, meetingID: String) throws {
        let row = try Int64.fetchOne(db, sql: "SELECT rowid FROM search WHERE meeting_id = ?", arguments: [meetingID])
        guard let title = try String.fetchOne(db, sql: "SELECT title FROM meetings WHERE id = ?", arguments: [meetingID])
        else {
            if let row { try db.execute(sql: "DELETE FROM search WHERE rowid = ?", arguments: [row]) }
            return
        }
        let notes = try MeetingNotes.fetch(db, meetingID: meetingID)
        try db.execute(
            sql: """
                INSERT OR REPLACE INTO search (rowid, meeting_id, title, notes, transcript, screens)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
            arguments: [
                row, meetingID, joined([title]), joined(noteLines(notes)),
                joined(try Segment.fetch(db, meetingID: meetingID).map(\.bestText)),
                joined(try Screen.fetch(db, meetingID: meetingID).map { $0.text ?? "" }),
            ])
    }

    private static func noteLines(_ notes: MeetingNotes?) -> [String] {
        guard let notes else { return [] }
        return notes.best.map { [$0.summary] + $0.blocks.map(\.text) } ?? notes.raw.lines.map(\.text)
    }

    private static func joined(_ lines: [String]) -> String {
        lines.map { $0.split(whereSeparator: \.isNewline).joined(separator: " ") }.joined(separator: "\n")
    }

    /// Newest meeting first. Within one, the title, then notes, then the transcript, then screens.
    static func search(_ db: Database, _ text: String, folderID: String?, dates: Range<Date>?, kind: MeetingKind? = nil) throws -> [SearchHit] {
        // Quoting each word keeps FTS5 from reading anything typed as a command.
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
            .filter { $0.contains { $0.isLetter || $0.isNumber } }
        guard !words.isEmpty else { return [] }
        let pattern = words.map { "\"\($0.replacing("\"", with: "\"\""))\"*" }.joined(separator: " ")

        var sql = """
            SELECT meetings.id, meetings.title AS name,
                highlight(search, 1, char(2), char(3)) AS title, highlight(search, 2, char(2), char(3)) AS notes,
                highlight(search, 3, char(2), char(3)) AS transcript, highlight(search, 4, char(2), char(3)) AS screens
            FROM search JOIN meetings ON meetings.id = search.meeting_id
            WHERE search MATCH ?
            """
        var arguments: StatementArguments = [pattern]
        if let folderID {
            sql += " AND meetings.folder_id = ?"
            arguments += [folderID]
        }
        if let dates {
            sql += " AND meetings.started_at >= ? AND meetings.started_at < ?"
            arguments += [Timestamp.text(dates.lowerBound), Timestamp.text(dates.upperBound)]
        }
        if let kind { sql += " AND \(kind.condition)" }
        sql += " ORDER BY meetings.started_at DESC, meetings.id"

        var hits: [SearchHit] = []
        let rows = try Row.fetchCursor(db, sql: sql, arguments: arguments)
        while let row = try rows.next() {
            hits += try self.hits(db, row, words: words)
        }
        return hits
    }

    private static func hits(_ db: Database, _ row: Row, words: [String]) throws -> [SearchHit] {
        let meetingID: String = row["id"]
        let transcript = markedLines(row["transcript"])
        let screens = markedLines(row["screens"])
        let segmentTimes = transcript.isEmpty ? [] : try Segment.fetch(db, meetingID: meetingID).map(\.startMs)
        let screenTimes = screens.isEmpty ? [] : try Screen.fetch(db, meetingID: meetingID).map(\.atMs)

        var found = (markedLines(row["title"]) + markedLines(row["notes"])).map { ($0.text, nil as Int?) }
        found += transcript.map { ($0.text, segmentTimes[$0.number]) }
        found += screens.map { ($0.text, screenTimes[$0.number]) }

        // A meeting matches when all the words are somewhere in it. Show the lines with the most of them.
        if words.count > 1 {
            let counts = found.map { line, _ in
                words.count { line.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
            }
            let most = counts.max() ?? 0
            found = zip(found, counts).filter { $0.1 == most }.map(\.0)
        }
        return found.prefix(mostHitsPerMeeting).map { line, atMs in
            SearchHit(meetingID: meetingID, title: row["name"], snippet: snippet(line), atMs: atMs)
        }
    }

    /// A common word can be on hundreds of lines, and nobody reads past the first few.
    static let mostHitsPerMeeting = 20

    private static let mark: UInt8 = 2

    /// The lines that hold a match, still carrying their marks.
    private static func markedLines(_ column: String) -> [(number: Int, text: String)] {
        column.utf8.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false).enumerated()
            .filter { $0.element.contains(mark) }
            .map { ($0.offset, String(decoding: $0.element, as: UTF8.self)) }
    }

    /// Up to 160 characters around the first match, without the marks.
    private static func snippet(_ line: String) -> String {
        let before = line.prefix { $0 != "\u{2}" }.count
        let plain = line.filter { $0 != "\u{2}" && $0 != "\u{3}" }
        guard plain.count > 160 else { return plain }
        let start = min(max(0, before - 60), plain.count - 160)
        let part = plain.dropFirst(start).prefix(160)
        return (start > 0 ? "…" : "") + part + (start + 160 < plain.count ? "…" : "")
    }
}
