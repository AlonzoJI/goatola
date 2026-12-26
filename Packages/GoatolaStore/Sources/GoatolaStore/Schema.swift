import GRDB

/// The database, one migration at a time. Never edit a migration once Jared has run it. Add another.
///
/// The MCP server reads these tables too. Times are UTC text such as `2026-12-21T20:33:00.000Z`,
/// so they sort in order.
enum Schema {
    static let tables = "1 tables"
    static let startingTemplates = "2 starting templates"
    static let answersInNotes = "3 answers in notes"
    static let askStaysClosed = "4 ask stays closed"
    static let videos = "5 videos"

    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration(tables) { db in try db.execute(sql: tablesSQL) }
        migrator.registerMigration(startingTemplates) { db in try StartingTemplates.insert(db) }
        migrator.registerMigration(answersInNotes) { db in
            try db.execute(sql: "ALTER TABLE questions ADD COLUMN in_notes INTEGER NOT NULL DEFAULT 0")
        }
        migrator.registerMigration(askStaysClosed) { db in
            try db.execute(sql: "ALTER TABLE meetings ADD COLUMN ask_stays_closed INTEGER NOT NULL DEFAULT 0")
        }
        migrator.registerMigration(videos) { db in
            try db.execute(sql: videosSQL)
            try StartingTemplates.insertVideoNotes(db)
        }
        return migrator
    }

    /// A video is a meeting with a row in `videos`. `context_videos` holds the ones attached to a meeting.
    private static let videosSQL = """
        CREATE TABLE videos (
            meeting_id TEXT PRIMARY KEY REFERENCES meetings(id),
            video_id TEXT NOT NULL UNIQUE,
            url TEXT NOT NULL,
            channel TEXT NOT NULL,
            lang TEXT);
        CREATE TABLE context_videos (
            meeting_id TEXT NOT NULL REFERENCES meetings(id),
            video_meeting_id TEXT NOT NULL REFERENCES videos(meeting_id),
            PRIMARY KEY (meeting_id, video_meeting_id));
        CREATE INDEX context_videos_by_video ON context_videos(video_meeting_id);
        """

    /// The spec's schema. `AUTOINCREMENT` stops a new row from taking the ID of a deleted one,
    /// because notes and answers cite segments and screens by ID.
    private static let tablesSQL = """
        CREATE TABLE folders (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL);
        CREATE TABLE templates (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            current_version INTEGER NOT NULL);
        CREATE TABLE template_versions (
            template_id TEXT NOT NULL REFERENCES templates(id),
            version INTEGER NOT NULL,
            persona TEXT NOT NULL,
            my_part TEXT NOT NULL,
            sections_json TEXT NOT NULL,
            ask_live INTEGER NOT NULL,
            created_at TEXT NOT NULL,
            PRIMARY KEY (template_id, version));
        CREATE TABLE template_files (
            template_id TEXT NOT NULL REFERENCES templates(id),
            name TEXT NOT NULL,
            text TEXT NOT NULL);
        CREATE TABLE template_suggestions (
            id TEXT PRIMARY KEY,
            template_id TEXT NOT NULL REFERENCES templates(id),
            change_json TEXT NOT NULL,
            meeting_ids_json TEXT NOT NULL,
            status TEXT NOT NULL);
        CREATE TABLE meetings (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            started_at TEXT NOT NULL,
            ended_at TEXT,
            folder_id TEXT REFERENCES folders(id),
            template_id TEXT REFERENCES templates(id),
            template_version INTEGER,
            my_part TEXT,
            calendar_event_id TEXT,
            series_id TEXT,
            status TEXT NOT NULL,
            audio_path TEXT,
            export_path TEXT,
            export_hash TEXT);
        CREATE TABLE guests (
            meeting_id TEXT NOT NULL REFERENCES meetings(id),
            name TEXT,
            email TEXT);
        CREATE TABLE segments (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            meeting_id TEXT NOT NULL REFERENCES meetings(id),
            source TEXT NOT NULL CHECK (source IN ('mic','system')),
            start_ms INTEGER NOT NULL,
            end_ms INTEGER NOT NULL,
            text TEXT NOT NULL,
            corrected_text TEXT,
            rms REAL);
        CREATE TABLE word_list (
            heard TEXT PRIMARY KEY,
            correct TEXT NOT NULL);
        CREATE TABLE questions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            meeting_id TEXT NOT NULL REFERENCES meetings(id),
            at_ms INTEGER,
            question TEXT NOT NULL,
            answer TEXT,
            sources_json TEXT);
        CREATE TABLE notes (
            meeting_id TEXT PRIMARY KEY REFERENCES meetings(id),
            raw_json TEXT NOT NULL,
            enhanced_json TEXT,
            edited_json TEXT,
            provider TEXT,
            model TEXT,
            updated_at TEXT NOT NULL);
        CREATE TABLE screens (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            meeting_id TEXT NOT NULL REFERENCES meetings(id),
            at_ms INTEGER NOT NULL,
            image_path TEXT,
            text TEXT);
        CREATE TABLE watched_calendars (
            calendar_id TEXT PRIMARY KEY,
            name TEXT NOT NULL);

        CREATE INDEX meetings_by_start ON meetings(started_at);
        CREATE INDEX meetings_by_folder ON meetings(folder_id);
        CREATE INDEX meetings_by_series ON meetings(series_id);
        CREATE INDEX guests_by_meeting ON guests(meeting_id);
        CREATE INDEX segments_by_meeting ON segments(meeting_id, start_ms);
        CREATE INDEX screens_by_meeting ON screens(meeting_id, at_ms);
        CREATE INDEX questions_by_meeting ON questions(meeting_id);
        CREATE INDEX template_files_by_template ON template_files(template_id);

        CREATE VIRTUAL TABLE search USING fts5(meeting_id UNINDEXED, title, notes, transcript, screens);
        """
}
