import Foundation
import GRDB
import GoatolaKit
import SQLite3

public enum SQLiteStoreError: Error, Sendable, Hashable {
    /// A newer Goatola made this library. Opening it here could damage it.
    case madeByNewerVersion
    /// Only final segments can be saved.
    case draftSegment
}

/// The library on disk. Every method that changes something has saved it by the time it returns.
public final class SQLiteMeetingStore: MeetingStore {
    public let folder: StoreFolder
    let pool: DatabasePool

    /// Opens the library, and creates or updates it first if needed.
    public init(folder: StoreFolder = .standard) throws {
        self.folder = folder
        try folder.create()
        pool = try Self.openPool(at: folder.database)
        if try pool.read(Schema.migrator.hasBeenSuperseded) { throw SQLiteStoreError.madeByNewerVersion }
        try Schema.migrator.migrate(pool)
    }

    static func openPool(at url: URL) throws -> DatabasePool {
        var configuration = Configuration()
        configuration.busyMode = .timeout(5)
        configuration.prepareDatabase { db in
            guard !db.configuration.readonly else { return }
            // Keeps the -wal and -shm files after a quit. A read-only process can't open the library without them.
            var on: CInt = 1
            let code = sqlite3_file_control(db.sqliteConnection, nil, SQLITE_FCNTL_PERSIST_WAL, &on)
            guard code == SQLITE_OK else { throw DatabaseError(resultCode: ResultCode(rawValue: code)) }
        }
        return try DatabasePool(path: url.path, configuration: configuration)
    }

    private func watch<Value: Sendable & Equatable>(
        _ read: @escaping @Sendable (Database) throws -> Value
    ) -> AsyncThrowingStream<Value, any Error> {
        let values = ValueObservation.tracking(read).removeDuplicates()
            .values(in: pool, bufferingPolicy: .bufferingNewest(1))
        return AsyncThrowingStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let task = Task {
                do {
                    for try await value in values { continuation.yield(value) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Changes one meeting and what search knows about it, all or nothing.
    private func change<Value: Sendable>(
        _ meetingID: String, _ body: @escaping @Sendable (Database) throws -> Value
    ) async throws -> Value {
        try await pool.write { db in
            guard try Bool.fetchOne(db, sql: "SELECT 1 FROM meetings WHERE id = ?", arguments: [meetingID]) != nil
            else { throw StoreError.notFound(meetingID) }
            let value = try body(db)
            try SearchIndex.update(db, meetingID: meetingID)
            return value
        }
    }

    // MARK: Meetings

    public func meetings(_ filter: MeetingFilter) async throws -> [MeetingRow] {
        try await pool.read { try Self.rows($0, filter) }
    }

    public func detail(_ meetingID: String) async throws -> MeetingDetail? {
        try await pool.read { try Self.detail($0, meetingID) }
    }

    public func watchMeetings(_ filter: MeetingFilter) -> AsyncThrowingStream<[MeetingRow], any Error> {
        watch { try Self.rows($0, filter) }
    }

    public func watchDetail(_ meetingID: String) -> AsyncThrowingStream<MeetingDetail?, any Error> {
        watch { try Self.detail($0, meetingID) }
    }

    public func isRecordingWithAskClosed() async throws -> Bool { try await pool.read(Self.isRecordingWithAskClosed) }

    public func watchRecordingWithAskClosed() -> AsyncThrowingStream<Bool, any Error> { watch(Self.isRecordingWithAskClosed) }

    @Sendable private static func isRecordingWithAskClosed(_ db: Database) throws -> Bool {
        try Bool.fetchOne(
            db,
            sql: """
                SELECT EXISTS (
                    SELECT 1 FROM meetings LEFT JOIN template_versions AS used
                        ON used.template_id = meetings.template_id AND used.version = meetings.template_version
                    WHERE status = 'recording' AND (ask_stays_closed OR used.ask_live = 0))
                """) ?? false
    }

    private static func rows(_ db: Database, _ filter: MeetingFilter) throws -> [MeetingRow] {
        var conditions = ["1"]
        var arguments = StatementArguments()
        if let folderID = filter.folderID {
            conditions.append("folder_id = ?")
            arguments += [folderID]
        }
        if let templateID = filter.templateID {
            conditions.append("template_id = ?")
            arguments += [templateID]
        }
        if let dates = filter.dates {
            conditions.append("started_at >= ? AND started_at < ?")
            arguments += [Timestamp.text(dates.lowerBound), Timestamp.text(dates.upperBound)]
        }
        if let kind = filter.kind { conditions.append(kind.condition) }
        // A negative limit means no limit.
        arguments += [filter.limit ?? -1]
        return try Row.fetchAll(
            db,
            sql: """
                SELECT meetings.*, json_extract(coalesce(edited_json, enhanced_json), '$.summary') AS summary
                FROM meetings LEFT JOIN notes ON notes.meeting_id = meetings.id
                WHERE \(conditions.joined(separator: " AND "))
                ORDER BY started_at DESC, id LIMIT ?
                """,
            arguments: arguments
        ).map { row in
            let meeting = try Meeting(row: row)
            return MeetingRow(
                meeting: meeting, summary: row["summary"], segments: try Segment.fetch(db, meetingID: meeting.id),
                video: try Video.fetch(db, meetingID: meeting.id))
        }
    }

    private static func detail(_ db: Database, _ meetingID: String) throws -> MeetingDetail? {
        guard let row = try Row.fetchOne(db, sql: "SELECT * FROM meetings WHERE id = ?", arguments: [meetingID])
        else { return nil }
        let meeting = try Meeting(row: row)
        return MeetingDetail(
            meeting: meeting,
            guests: try Row.fetchAll(
                db, sql: "SELECT * FROM guests WHERE meeting_id = ? ORDER BY rowid", arguments: [meetingID]
            ).map { Guest(name: $0["name"], email: $0["email"]) },
            folder: try Row.fetchOne(db, sql: "SELECT * FROM folders WHERE id = ?", arguments: [meeting.folderID])
                .map { Folder(id: $0["id"], name: $0["name"]) },
            template: try Row.fetchOne(
                db, sql: "SELECT * FROM template_versions WHERE template_id = ? AND version = ?",
                arguments: [meeting.templateID, meeting.templateVersion]
            ).map(TemplateVersion.init(row:)),
            segments: try Segment.fetch(db, meetingID: meetingID),
            notes: try MeetingNotes.fetch(db, meetingID: meetingID),
            screens: try Screen.fetch(db, meetingID: meetingID),
            questions: try Row.fetchAll(
                db, sql: "SELECT * FROM questions WHERE meeting_id = ? ORDER BY id", arguments: [meetingID]
            ).map(Question.init(row:)),
            video: try Video.fetch(db, meetingID: meetingID),
            contextVideos: try ContextVideo.fetch(db, meetingID: meetingID))
    }

    public func save(_ meeting: Meeting, guests: [Guest]?) async throws {
        try await pool.write { try Self.save($0, meeting, guests: guests) }
    }

    private static func save(_ db: Database, _ meeting: Meeting, guests: [Guest]?) throws {
        try db.execute(
            sql: """
                INSERT INTO meetings
                    (id, title, started_at, ended_at, folder_id, template_id, template_version, my_part,
                     calendar_event_id, series_id, status, audio_path, export_path, export_hash,
                     ask_stays_closed)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT (id) DO UPDATE SET
                    title = excluded.title, started_at = excluded.started_at, ended_at = excluded.ended_at,
                    folder_id = excluded.folder_id, template_id = excluded.template_id,
                    template_version = excluded.template_version, my_part = excluded.my_part,
                    calendar_event_id = excluded.calendar_event_id, series_id = excluded.series_id,
                    status = excluded.status, audio_path = excluded.audio_path,
                    export_path = excluded.export_path, export_hash = excluded.export_hash,
                    ask_stays_closed = excluded.ask_stays_closed
                """,
            arguments: [
                meeting.id, meeting.title, Timestamp.text(meeting.startedAt),
                meeting.endedAt.map(Timestamp.text), meeting.folderID, meeting.templateID,
                meeting.templateVersion, meeting.myPart, meeting.calendarEventID, meeting.seriesID,
                meeting.status, meeting.audioPath, meeting.exportPath, meeting.exportHash,
                meeting.askStaysClosed,
            ])
        if let guests {
            try db.execute(sql: "DELETE FROM guests WHERE meeting_id = ?", arguments: [meeting.id])
            for guest in guests {
                try db.execute(
                    sql: "INSERT INTO guests (meeting_id, name, email) VALUES (?, ?, ?)",
                    arguments: [meeting.id, guest.name, guest.email])
            }
        }
        try SearchIndex.update(db, meetingID: meeting.id)
    }

    /// Also deletes the audio and pictures. If that fails the meeting stays, so it can be tried again.
    public func deleteMeeting(_ meetingID: String) async throws {
        guard let files = try await pool.read({ try KeptFiles.fetch($0, meetingID: meetingID) }) else { return }
        try files.remove(from: folder)
        try await pool.write { db in
            // Attached videos go first, because they point at both the meeting and the video.
            try db.execute(
                sql: "DELETE FROM context_videos WHERE meeting_id = ? OR video_meeting_id = ?",
                arguments: [meetingID, meetingID])
            for table in ["videos", "guests", "segments", "questions", "notes", "screens"] {
                try db.execute(sql: "DELETE FROM \(table) WHERE meeting_id = ?", arguments: [meetingID])
            }
            try db.execute(sql: "DELETE FROM meetings WHERE id = ?", arguments: [meetingID])
            try SearchIndex.update(db, meetingID: meetingID)
        }
    }

    // MARK: Videos

    public func addVideo(_ video: Video, as meeting: Meeting, passages: [CaptionLine]) async throws {
        try await pool.write { db in
            guard try !Self.exists(db, "meetings", meeting.id) else { return }
            try Self.save(db, meeting, guests: nil)
            try db.execute(
                sql: "INSERT INTO videos (meeting_id, video_id, url, channel, lang) VALUES (?, ?, ?, ?, ?)",
                arguments: [meeting.id, video.videoID, video.url.absoluteString, video.channel, video.lang])
            for passage in passages { _ = try Self.insert(db, HeardSegment(caption: passage), meeting.id) }
            try SearchIndex.update(db, meetingID: meeting.id)
        }
    }

    public func attachVideo(_ videoMeetingID: String, to meetingID: String) async throws {
        try await pool.write { db in
            guard try Self.exists(db, "videos", videoMeetingID) else { throw StoreError.notFound(videoMeetingID) }
            guard try Self.exists(db, "meetings", meetingID), try !Self.exists(db, "videos", meetingID)
            else { throw StoreError.notFound(meetingID) }
            let attached = try String.fetchAll(
                db, sql: "SELECT video_meeting_id FROM context_videos WHERE meeting_id = ?", arguments: [meetingID])
            guard !attached.contains(videoMeetingID) else { return }
            guard attached.count < ContextVideo.most else { throw StoreError.tooManyVideos }
            try db.execute(
                sql: "INSERT INTO context_videos (meeting_id, video_meeting_id) VALUES (?, ?)",
                arguments: [meetingID, videoMeetingID])
        }
    }

    public func detachVideo(_ videoMeetingID: String, from meetingID: String) async throws {
        try await pool.write { db in
            try db.execute(
                sql: "DELETE FROM context_videos WHERE meeting_id = ? AND video_meeting_id = ?",
                arguments: [meetingID, videoMeetingID])
        }
    }

    private static func exists(_ db: Database, _ table: String, _ meetingID: String) throws -> Bool {
        let column = table == "meetings" ? "id" : "meeting_id"
        return try Bool.fetchOne(
            db, sql: "SELECT EXISTS (SELECT 1 FROM \(table) WHERE \(column) = ?)", arguments: [meetingID]) ?? false
    }

    // MARK: Transcript

    @discardableResult
    public func append(_ heard: HeardSegment, to meetingID: String) async throws -> Segment {
        guard heard.isFinal else { throw SQLiteStoreError.draftSegment }
        return try await change(meetingID) { try Self.insert($0, heard, meetingID) }
    }

    public func replaceSegments(_ heard: [HeardSegment], in meetingID: String) async throws {
        guard heard.allSatisfy(\.isFinal) else { throw SQLiteStoreError.draftSegment }
        try await change(meetingID) { db in
            let old = try Segment.fetch(db, meetingID: meetingID)
            try db.execute(sql: "DELETE FROM segments WHERE meeting_id = ?", arguments: [meetingID])
            let new = try heard.map { try Self.insert(db, $0, meetingID) }
            try Self.carry(CarriedCorrections(from: old, to: new), db, meetingID)
        }
    }

    /// Keeps Jared's fixes, and points answers and notes at the new lines.
    private static func carry(_ carried: CarriedCorrections, _ db: Database, _ meetingID: String) throws {
        for (id, text) in carried.corrected {
            try db.execute(sql: "UPDATE segments SET corrected_text = ? WHERE id = ?", arguments: [text, id])
        }
        guard !carried.newIDs.isEmpty else { return }
        for row in try Row.fetchAll(
            db, sql: "SELECT id, sources_json FROM questions WHERE meeting_id = ?", arguments: [meetingID])
        {
            guard let sources: [AnswerSource] = try JSONText.decode(ifPresent: row["sources_json"]) else { continue }
            let moved = sources.map { source in
                guard case .transcript(let id, let atMs) = source, let new = carried.newIDs[id] else { return source }
                return .transcript(segmentID: new, atMs: atMs)
            }
            try db.execute(
                sql: "UPDATE questions SET sources_json = ? WHERE id = ?",
                arguments: [try JSONText.encode(moved), row["id"] as Int64])
        }
        for column in ["enhanced_json", "edited_json"] {
            let json = try String.fetchOne(db, sql: "SELECT \(column) FROM notes WHERE meeting_id = ?", arguments: [meetingID])
            guard var note: NoteDocument = try JSONText.decode(ifPresent: json) else { continue }
            for index in note.blocks.indices {
                note.blocks[index].segmentIDs = note.blocks[index].segmentIDs.map { carried.newIDs[$0] ?? $0 }
            }
            try db.execute(
                sql: "UPDATE notes SET \(column) = ? WHERE meeting_id = ?", arguments: [try JSONText.encode(note), meetingID])
        }
    }

    private static func insert(_ db: Database, _ heard: HeardSegment, _ meetingID: String) throws -> Segment {
        try db.execute(
            sql: "INSERT INTO segments (meeting_id, source, start_ms, end_ms, text, rms) VALUES (?, ?, ?, ?, ?, ?)",
            arguments: [meetingID, heard.source, heard.startMs, heard.endMs, heard.text, heard.rms])
        return Segment(
            id: db.lastInsertedRowID, meetingID: meetingID, source: heard.source, startMs: heard.startMs,
            endMs: heard.endMs, text: heard.text, rms: heard.rms)
    }

    public func setCorrections(_ corrections: [Int64: String?]) async throws {
        try await pool.write { db in
            var changed: Set<String> = []
            for (id, text) in corrections {
                let meetingID = try String.fetchOne(
                    db, sql: "UPDATE segments SET corrected_text = ? WHERE id = ? RETURNING meeting_id",
                    arguments: [text, id])
                if let meetingID { changed.insert(meetingID) }
            }
            for meetingID in changed { try SearchIndex.update(db, meetingID: meetingID) }
        }
    }

    public func wordList() async throws -> [WordFix] {
        try await pool.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM word_list ORDER BY heard")
                .map { WordFix(heard: $0["heard"], correct: $0["correct"]) }
        }
    }

    public func saveWord(_ word: WordFix) async throws {
        try await pool.write { db in
            try db.execute(
                sql: "INSERT OR REPLACE INTO word_list (heard, correct) VALUES (?, ?)",
                arguments: [word.heard, word.correct])
        }
    }

    public func removeWord(heard: String) async throws {
        try await pool.write { try $0.execute(sql: "DELETE FROM word_list WHERE heard = ?", arguments: [heard]) }
    }

    // MARK: Notes

    public func saveRawNotes(_ raw: RawNotes, for meetingID: String) async throws {
        try await change(meetingID) { db in
            try db.execute(
                sql: """
                    INSERT INTO notes (meeting_id, raw_json, updated_at) VALUES (?, ?, ?)
                    ON CONFLICT (meeting_id) DO UPDATE SET
                        raw_json = excluded.raw_json, updated_at = excluded.updated_at
                    """,
                arguments: [meetingID, try JSONText.encode(raw), Timestamp.text(.now)])
        }
    }

    public func saveEnhancedNote(
        _ note: NoteDocument, provider: ModelProvider?, model: String, for meetingID: String
    ) async throws {
        try await change(meetingID) { db in
            if note.blocks.isEmpty, let old = try Self.bestNote(db, meetingID), !old.blocks.isEmpty {
                throw StoreError.emptyNote
            }
            // The empty raw notes are only for a meeting where nothing was typed. An update leaves them alone.
            try db.execute(
                sql: """
                    INSERT INTO notes (meeting_id, raw_json, enhanced_json, provider, model, updated_at)
                    VALUES (?, ?, ?, ?, ?, ?)
                    ON CONFLICT (meeting_id) DO UPDATE SET
                        enhanced_json = excluded.enhanced_json, edited_json = NULL, provider = excluded.provider,
                        model = excluded.model, updated_at = excluded.updated_at
                    """,
                arguments: [
                    meetingID, try JSONText.encode(RawNotes()), try JSONText.encode(note), provider, model,
                    Timestamp.text(.now),
                ])
        }
    }

    private static func bestNote(_ db: Database, _ meetingID: String) throws -> NoteDocument? {
        let json = try String.fetchOne(
            db, sql: "SELECT coalesce(edited_json, enhanced_json) FROM notes WHERE meeting_id = ?", arguments: [meetingID])
        return try json.map { try JSONText.decode($0) }
    }

    public func saveEditedNote(_ note: NoteDocument, for meetingID: String) async throws {
        try await change(meetingID) { db in
            try db.execute(
                sql: "UPDATE notes SET edited_json = ?, updated_at = ? WHERE meeting_id = ?",
                arguments: [try JSONText.encode(note), Timestamp.text(.now), meetingID])
            guard db.changesCount > 0 else { throw StoreError.notFound(meetingID) }
        }
    }

    // MARK: Screens and questions

    @discardableResult
    public func addScreen(_ screen: CapturedScreen, to meetingID: String) async throws -> Screen {
        try await change(meetingID) { db in
            try db.execute(
                sql: "INSERT INTO screens (meeting_id, at_ms, image_path, text) VALUES (?, ?, ?, ?)",
                arguments: [meetingID, screen.atMs, screen.imagePath, screen.text])
            return Screen(
                id: db.lastInsertedRowID, meetingID: meetingID, atMs: screen.atMs, imagePath: screen.imagePath,
                text: screen.text)
        }
    }

    public func deleteScreen(_ screenID: Int64) async throws {
        let found = try await pool.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM screens WHERE id = ?", arguments: [screenID])
                .map(Screen.init(row:))
        }
        guard let screen = found else { return }
        if let path = screen.imagePath { try StoreFolder.remove(URL(filePath: path)) }
        try await change(screen.meetingID) { db in
            try db.execute(sql: "DELETE FROM screens WHERE id = ?", arguments: [screenID])
        }
    }

    @discardableResult
    public func addQuestion(
        _ question: String, atMs: Int?, answer: Answer?, to meetingID: String
    ) async throws -> Question {
        try await change(meetingID) { db in
            try db.execute(
                sql: "INSERT INTO questions (meeting_id, at_ms, question, answer, sources_json) VALUES (?, ?, ?, ?, ?)",
                arguments: [
                    meetingID, atMs, question, answer?.text, try answer.map { try JSONText.encode($0.sources) },
                ])
            return Question(
                id: db.lastInsertedRowID, meetingID: meetingID, atMs: atMs, question: question,
                answer: answer?.text, sources: answer?.sources ?? [])
        }
    }

    public func addToNotes(questionID: Int64) async throws {
        try await pool.write { db in
            try db.execute(sql: "UPDATE questions SET in_notes = 1 WHERE id = ?", arguments: [questionID])
        }
    }

    // MARK: Folders

    public func folders() async throws -> [Folder] {
        try await pool.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM folders ORDER BY name COLLATE NOCASE")
                .map { Folder(id: $0["id"], name: $0["name"]) }
        }
    }

    public func saveFolder(_ folder: Folder) async throws {
        try await pool.write { db in
            try db.execute(
                sql: "INSERT INTO folders (id, name) VALUES (?, ?) ON CONFLICT (id) DO UPDATE SET name = excluded.name",
                arguments: [folder.id, folder.name])
        }
    }

    public func deleteFolder(_ folderID: String) async throws {
        try await pool.write { db in
            try db.execute(sql: "UPDATE meetings SET folder_id = NULL WHERE folder_id = ?", arguments: [folderID])
            try db.execute(sql: "DELETE FROM folders WHERE id = ?", arguments: [folderID])
        }
    }

    // MARK: Templates

    public func templates() async throws -> [Template] {
        try await pool.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM templates ORDER BY rowid")
                .map { Template(id: $0["id"], name: $0["name"], currentVersion: $0["current_version"]) }
        }
    }

    public func templateVersions(_ templateID: String) async throws -> [TemplateVersion] {
        try await pool.read { db in
            try Row.fetchAll(
                db, sql: "SELECT * FROM template_versions WHERE template_id = ? ORDER BY version DESC",
                arguments: [templateID]
            ).map(TemplateVersion.init(row:))
        }
    }

    @discardableResult
    public func saveTemplate(named name: String, _ version: TemplateVersion) async throws -> Template {
        try await pool.write { db in
            var version = version
            let last = try Int.fetchOne(
                db, sql: "SELECT max(version) FROM template_versions WHERE template_id = ?",
                arguments: [version.templateID])
            version.version = (last ?? 0) + 1
            try db.execute(
                sql: """
                    INSERT INTO templates (id, name, current_version) VALUES (?, ?, ?)
                    ON CONFLICT (id) DO UPDATE SET name = excluded.name, current_version = excluded.current_version
                    """,
                arguments: [version.templateID, name, version.version])
            try version.insert(db)
            return Template(id: version.templateID, name: name, currentVersion: version.version)
        }
    }

    public func templateFiles(_ templateID: String) async throws -> [TemplateFile] {
        try await pool.read { db in
            try Row.fetchAll(
                db, sql: "SELECT * FROM template_files WHERE template_id = ? ORDER BY rowid", arguments: [templateID]
            ).map { TemplateFile(templateID: templateID, name: $0["name"], text: $0["text"]) }
        }
    }

    public func setTemplateFiles(_ files: [TemplateFile], for templateID: String) async throws {
        try await pool.write { db in
            try db.execute(sql: "DELETE FROM template_files WHERE template_id = ?", arguments: [templateID])
            for file in files {
                try db.execute(
                    sql: "INSERT INTO template_files (template_id, name, text) VALUES (?, ?, ?)",
                    arguments: [templateID, file.name, file.text])
            }
        }
    }

    public func suggestions(_ templateID: String) async throws -> [TemplateSuggestion] {
        try await pool.read { db in
            try Row.fetchAll(
                db, sql: "SELECT * FROM template_suggestions WHERE template_id = ? ORDER BY rowid",
                arguments: [templateID]
            ).map { row in
                TemplateSuggestion(
                    id: row["id"], templateID: templateID, change: try JSONText.decode(row["change_json"]),
                    meetingIDs: try JSONText.decode(row["meeting_ids_json"]), status: row["status"])
            }
        }
    }

    public func saveSuggestion(_ suggestion: TemplateSuggestion) async throws {
        try await pool.write { db in
            try db.execute(
                sql: """
                    INSERT INTO template_suggestions (id, template_id, change_json, meeting_ids_json, status)
                    VALUES (?, ?, ?, ?, ?)
                    ON CONFLICT (id) DO UPDATE SET
                        template_id = excluded.template_id, change_json = excluded.change_json,
                        meeting_ids_json = excluded.meeting_ids_json, status = excluded.status
                    """,
                arguments: [
                    suggestion.id, suggestion.templateID, try JSONText.encode(suggestion.change),
                    try JSONText.encode(suggestion.meetingIDs), suggestion.status,
                ])
        }
    }

    // MARK: Calendar

    public func watchedCalendars() async throws -> [WatchedCalendar] {
        try await pool.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM watched_calendars ORDER BY rowid")
                .map { WatchedCalendar(id: $0["calendar_id"], name: $0["name"]) }
        }
    }

    public func setWatchedCalendars(_ calendars: [WatchedCalendar]) async throws {
        try await pool.write { db in
            try db.execute(sql: "DELETE FROM watched_calendars")
            for calendar in calendars {
                try db.execute(
                    sql: "INSERT INTO watched_calendars (calendar_id, name) VALUES (?, ?)",
                    arguments: [calendar.id, calendar.name])
            }
        }
    }

    public func lastChoice(seriesID: String) async throws -> LastChoice? {
        try await pool.read { db in
            try Row.fetchOne(
                db,
                sql: "SELECT folder_id, template_id FROM meetings WHERE series_id = ? ORDER BY started_at DESC LIMIT 1",
                arguments: [seriesID]
            ).map { LastChoice(folderID: $0["folder_id"], templateID: $0["template_id"]) }
        }
    }

    // MARK: Search and upkeep

    public func search(
        _ text: String, folderID: String?, dates: Range<Date>?, kind: MeetingKind?
    ) async throws -> [SearchHit] {
        try await pool.read { try SearchIndex.search($0, text, folderID: folderID, dates: dates, kind: kind) }
    }

    public func markInterrupted() async throws -> [Meeting] {
        try await pool.write { db in
            try Row.fetchAll(
                db, sql: "UPDATE meetings SET status = ? WHERE status = ? RETURNING *",
                arguments: [MeetingStatus.interrupted, MeetingStatus.recording]
            ).map(Meeting.init(row:))
        }
    }
}
