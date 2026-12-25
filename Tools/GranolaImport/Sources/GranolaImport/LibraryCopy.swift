import Foundation
import GoatolaStore
import SQLite3

enum LibraryCopy {
    /// Copies the database with SQLite's own backup, which is safe while something else has it open.
    /// The original is opened for reading only.
    static func make(of database: URL, at copy: URL) throws(ImportError) {
        var source: OpaquePointer?
        var target: OpaquePointer?
        var isDone = false
        defer {
            sqlite3_close(source)
            sqlite3_close(target)
            if !isDone { try? FileManager.default.removeItem(at: copy) }
        }
        // Made first, so that nobody else on this Mac can ever read it.
        guard FileManager.default.createFile(atPath: copy.path, contents: nil, attributes: [.posixPermissions: 0o600]),
            sqlite3_open_v2(database.path, &source, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
            sqlite3_busy_timeout(source, 5_000) == SQLITE_OK,
            sqlite3_open_v2(copy.path, &target, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK,
            let backup = sqlite3_backup_init(target, "main", source, "main")
        else { throw .couldNotCopyLibrary }
        let step = sqlite3_backup_step(backup, -1)
        isDone = sqlite3_backup_finish(backup) == SQLITE_OK && step == SQLITE_DONE
        guard isDone else { throw .couldNotCopyLibrary }
    }

    /// Runs the body against a private copy of the library that is deleted afterwards.
    static func withTemporary<Value>(
        of library: StoreFolder, _ body: (StoreFolder) async throws -> Value
    ) async throws -> Value {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "goatola-trial-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: root) }
        let copy = StoreFolder(root: root)
        if FileManager.default.fileExists(atPath: library.database.path) {
            try make(of: library.database, at: copy.database)
        }
        return try await body(copy)
    }
}
