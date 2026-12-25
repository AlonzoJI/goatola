import Foundation
import GoatolaStore

/// One export folder and the library it goes into.
public struct GranolaImport: Sendable {
    public let export: URL
    public let library: StoreFolder

    public init(export: URL, library: StoreFolder) throws(ImportError) {
        self.export = export
        self.library = library
        guard !ExportFolder.isInsideRepository(export) else { throw .insideRepository }
    }

    /// Does the whole import on a copy of the library, so the counts are what a real run would do.
    public func trial() async throws -> ImportReport {
        let files = try ExportFolder.files(in: export)
        return try await LibraryCopy.withTemporary(of: library) { copy in
            try await Importer(store: SQLiteMeetingStore(folder: copy)).run(files)
        }
    }

    /// Returns where the backup went, or nil when there is no library yet.
    public func backUp(now: Date = .now) throws -> URL? {
        guard FileManager.default.fileExists(atPath: library.database.path) else { return nil }
        let folder = library.root.appending(path: "Backups", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let time = now.formatted(
            .verbatim(
                "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)",
                timeZone: .current, calendar: Calendar(identifier: .gregorian)))
        let backup = folder.appending(path: "Before Granola import \(time).sqlite")
        guard !FileManager.default.fileExists(atPath: backup.path) else { throw ImportError.couldNotCopyLibrary }
        try LibraryCopy.make(of: library.database, at: backup)
        return backup
    }

    /// Changes the library. Call `backUp` first.
    public func run() async throws -> ImportReport {
        try await Importer(store: SQLiteMeetingStore(folder: library)).run(ExportFolder.files(in: export))
    }
}
