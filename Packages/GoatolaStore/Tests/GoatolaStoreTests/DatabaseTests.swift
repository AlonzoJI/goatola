import Foundation
import GRDB
import GoatolaKit
import Testing

@testable import GoatolaStore

@Suite struct DatabaseTests {
    /// Every column from docs/SPEC.md. The MCP server depends on these names.
    @Test func tablesMatchTheSpec() async throws {
        let spec = [
            "folders": "id name",
            "templates": "id name current_version",
            "template_versions": "template_id version persona my_part sections_json ask_live created_at",
            "template_files": "template_id name text",
            "template_suggestions": "id template_id change_json meeting_ids_json status",
            "meetings": "id title started_at ended_at folder_id template_id template_version my_part "
                + "calendar_event_id series_id status audio_path export_path export_hash ask_stays_closed",
            "guests": "meeting_id name email",
            "segments": "id meeting_id source start_ms end_ms text corrected_text rms",
            "word_list": "heard correct",
            "questions": "id meeting_id at_ms question answer sources_json in_notes",
            "notes": "meeting_id raw_json enhanced_json edited_json provider model updated_at",
            "screens": "id meeting_id at_ms image_path text",
            "watched_calendars": "calendar_id name",
            "search": "meeting_id title notes transcript screens",
        ]
        let store = try makeStore()
        for (table, columns) in spec {
            let found = try await store.pool.read { try $0.columns(in: table).map(\.name) }
            #expect(found.joined(separator: " ") == columns)
        }
    }

    @Test func updatesAnOlderLibraryWithoutLosingAnything() async throws {
        let folder = temporaryFolder()
        try folder.create()
        do {
            let old = try SQLiteMeetingStore.openPool(at: folder.database)
            try Schema.migrator.migrate(old, upTo: Schema.tables)
            try await old.write { db in
                try db.execute(sql: """
                    INSERT INTO meetings (id, title, started_at, status)
                    VALUES ('a', 'Old one', '2026-12-01T10:00:00.000Z', 'finished')
                    """)
            }
            try old.close()
        }
        let store = try SQLiteMeetingStore(folder: folder)
        #expect(try await store.detail("a")?.meeting.title == "Old one")
        #expect(try await store.templates().count == 4)
    }

    @Test func openingAgainKeepsEditsToTheStartingTemplates() async throws {
        let first = try makeStore()
        var version = try #require(try await first.templateVersions("lecture").first)
        version.persona = "Mine"
        try await first.saveTemplate(named: "My lectures", version)

        let second = try SQLiteMeetingStore(folder: first.folder)
        #expect(try await second.templates().map(\.name).contains("My lectures"))
        #expect(try await second.templates().count == 4)
        #expect(try await second.templateVersions("lecture").map(\.version) == [2, 1])
    }

    @Test func refusesALibraryFromANewerVersion() async throws {
        let store = try makeStore()
        try await store.pool.write { try $0.execute(sql: "INSERT INTO grdb_migrations VALUES ('99 from the future')") }
        #expect(throws: SQLiteStoreError.madeByNewerVersion) { try SQLiteMeetingStore(folder: store.folder) }
    }

    @Test func startingTemplatesCoverTheSpec() async throws {
        let store = try makeStore()
        let templates = try await store.templates()
        #expect(templates.map(\.id) == Sample.templates.map(\.id))
        #expect(templates.map(\.name) == Sample.templates.map(\.name))
        for template in templates {
            let version = try #require(try await store.templateVersions(template.id).first)
            #expect(!version.persona.isEmpty && !version.sections.isEmpty)
            #expect(version.askLive == (template.id != "real-interview"))
        }
    }

    /// Runs in a second process that saves a meeting and is then killed halfway through a write.
    @Test func killedProcessLosesOnlyTheUnfinishedWrite() async throws {
        let folder = temporaryFolder()
        await #expect(processExitsWith: .signal(SIGKILL)) { [path = folder.root.path as String] in
            let store = try SQLiteMeetingStore(folder: StoreFolder(root: URL(filePath: path)))
            try await store.save(Meeting(id: "a", title: "Call", startedAt: .now, status: .recording), guests: nil)
            try await store.saveRawNotes(RawNotes(lines: [RawLine(text: "typed")]), for: "a")
            for index in 0..<50 { try await store.append(heard("line \(index)", at: index * 1_000), to: "a") }
            try await store.pool.write { db in
                try db.execute(sql: """
                    INSERT INTO segments (meeting_id, source, start_ms, end_ms, text)
                    VALUES ('a', 'mic', 50000, 50900, 'never finished')
                    """)
                kill(getpid(), SIGKILL)
                // The signal can land a moment later, so stay inside the open write until it does.
                while true { sleep(1) }
            }
        }

        let store = try SQLiteMeetingStore(folder: folder)
        #expect(try await store.markInterrupted().map(\.id) == ["a"])
        let detail = try #require(try await store.detail("a"))
        #expect(detail.meeting.status == .interrupted)
        #expect(detail.segments.map(\.text) == (0..<50).map { "line \($0)" })
        #expect(detail.notes?.raw.lines.map(\.text) == ["typed"])
        #expect(try await store.search("49", folderID: nil, dates: nil).map(\.atMs) == [49_000])
        #expect(try await store.pool.read { try String.fetchOne($0, sql: "PRAGMA integrity_check") } == "ok")
    }

    @Test func anotherProcessCanReadDuringAWriteAndAfterAQuit() async throws {
        let store = try makeStore()
        try await store.save(Meeting(id: "a", title: "Call", startedAt: .now, status: .recording), guests: nil)
        try await store.append(heard("saved"), to: "a")
        let path = store.folder.database.path
        let during = try await store.pool.write { db in
            try db.execute(sql: "UPDATE segments SET text = 'not yet'")
            return try readElsewhere(path)
        }
        #expect(during == "saved")
        try store.pool.close()
        #expect(try readElsewhere(path) == "not yet")
    }
}

/// Reads the segments with the sqlite3 command, as a separate read-only process.
private func readElsewhere(_ path: String) throws -> String {
    let process = Process()
    process.executableURL = URL(filePath: "/usr/bin/sqlite3")
    process.arguments = ["-readonly", path, "SELECT text FROM segments"]
    let output = Pipe()
    process.standardOutput = output
    try process.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
}
