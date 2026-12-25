import Foundation
import GRDB
import GoatolaKit

/// The audio and pictures one meeting still has on disk.
struct KeptFiles: Sendable {
    let audioPath: String?
    let imagePaths: [String]

    static func fetch(_ db: Database, meetingID: String) throws -> KeptFiles? {
        guard let row = try Row.fetchOne(db, sql: "SELECT audio_path FROM meetings WHERE id = ?", arguments: [meetingID])
        else { return nil }
        return KeptFiles(
            audioPath: row["audio_path"],
            imagePaths: try String.fetchAll(
                db, sql: "SELECT image_path FROM screens WHERE meeting_id = ? AND image_path IS NOT NULL",
                arguments: [meetingID]))
    }

    func remove(from folder: StoreFolder) throws {
        for path in imagePaths { try StoreFolder.remove(URL(filePath: path)) }
        if let audioPath { try folder.removeAudio(at: audioPath) }
    }
}

extension SQLiteMeetingStore {
    /// Skips a meeting whose files can't be deleted and tries it again next time.
    @discardableResult
    public func cleanUp(now: Date, keepDays: Int) async throws -> [String] {
        let cutoff = Timestamp.text(now.addingTimeInterval(-Double(keepDays) * 86_400))
        let old = try await pool.read { db in
            let finished = MeetingStatus.allCases.filter(\.hasFinishedTranscript)
            return try String.fetchAll(
                db,
                sql: """
                    SELECT id FROM meetings
                    WHERE coalesce(ended_at, started_at) <= ?
                        AND status IN (\(databaseQuestionMarks(count: finished.count)))
                        AND (audio_path IS NOT NULL OR EXISTS (
                            SELECT 1 FROM screens WHERE meeting_id = meetings.id AND image_path IS NOT NULL))
                    ORDER BY started_at DESC
                    """,
                arguments: [cutoff] + StatementArguments(finished))
        }
        var cleaned: [String] = []
        for meetingID in old {
            // Files go first. If Goatola quits in between, the next cleanup finds them gone and carries on.
            guard let files = try await pool.read({ try KeptFiles.fetch($0, meetingID: meetingID) }),
                (try? files.remove(from: folder)) != nil
            else { continue }
            try await pool.write { db in
                try db.execute(sql: "UPDATE meetings SET audio_path = NULL WHERE id = ?", arguments: [meetingID])
                try db.execute(sql: "UPDATE screens SET image_path = NULL WHERE meeting_id = ?", arguments: [meetingID])
            }
            cleaned.append(meetingID)
        }
        return cleaned
    }

    /// Cleans up now and then once a day until the task is cancelled. Start it at launch.
    /// `keepDays` is read each time, so a change in Settings counts from the next day.
    public func cleanUpDaily(keepDays: @escaping @Sendable () async -> Int) async {
        while !Task.isCancelled {
            _ = try? await cleanUp(now: .now, keepDays: await keepDays())
            // This clock keeps counting while the Mac sleeps.
            try? await Task.sleep(for: .seconds(86_400), clock: .continuous)
        }
    }
}
