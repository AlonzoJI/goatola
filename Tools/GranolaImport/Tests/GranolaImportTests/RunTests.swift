import Foundation
import GoatolaKit
import GoatolaStore
import Testing

@testable import GranolaImport

@Suite(.serialized) struct RunTests {
    /// The bytes of every file, so a trial can be shown to leave no trace.
    private func contents(_ folder: URL) throws -> [String: Data] {
        var files: [String: Data] = [:]
        for path in try FileManager.default.subpathsOfDirectory(atPath: folder.path) {
            // Readers mark the shared memory file while they look. It holds no meetings.
            guard !path.hasSuffix("-shm"), let data = try? Data(contentsOf: folder.appending(path: path)) else { continue }
            files[path] = data
        }
        return files
    }

    private func leftovers() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)
            .filter { $0.hasPrefix("goatola-trial-") }
    }

    @Test func trialWithNoLibraryMakesNone() async throws {
        let place = try Place()
        try place.fill()
        let granola = try GranolaImport(export: place.export, library: place.library)
        #expect(try await granola.trial().new == 5)
        #expect(!FileManager.default.fileExists(atPath: place.library.root.path))
        #expect(try granola.backUp() == nil)
    }

    @Test func trialChangesNothingAndMatchesTheRealRun() async throws {
        let place = try Place()
        try place.write("a", words: ["Hello"])
        _ = try await place.importAll()
        try place.fill()
        let before = try contents(place.root)
        let granola = try GranolaImport(export: place.export, library: place.library)
        let trial = try await granola.trial()
        #expect(try contents(place.root) == before)
        #expect(try leftovers().isEmpty)
        #expect(trial.new == 4 && trial.filledIn == 1)
        #expect(try await granola.run() == trial)
        #expect(try await granola.trial().changesAnything == false)
    }

    @Test func backupHoldsTheLibraryFromBefore() async throws {
        let place = try Place()
        try place.write("a", words: ["Hello"])
        _ = try await place.importAll()
        // Open while it is copied, as it would be with recent changes still in the write-ahead log.
        let open = try SQLiteMeetingStore(folder: place.library)
        try await open.saveFolder(Folder(id: "f", name: "Recent"))
        let before = try await place.everything()
        try place.fill()
        let granola = try GranolaImport(export: place.export, library: place.library)
        let backup = try #require(try granola.backUp())
        _ = try await granola.run()
        #expect(try await place.everything().count == 5)

        let mode = try FileManager.default.attributesOfItem(atPath: backup.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
        let restored = try Place()
        try FileManager.default.createDirectory(at: restored.library.root, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: backup, to: restored.library.database)
        #expect(try await restored.everything() == before)
        #expect(try await SQLiteMeetingStore(folder: restored.library).folders().map(\.name) == ["Recent"])
    }

    @Test func refusesABadFolder() async throws {
        let place = try Place()
        let empty = try GranolaImport(export: place.export, library: place.library)
        await #expect(throws: ImportError.nothingToRead) { try await empty.trial() }
        let missing = try GranolaImport(export: place.root.appending(path: "gone"), library: place.library)
        await #expect(throws: ImportError.noFolder) { try await missing.trial() }
        try FileManager.default.createDirectory(at: place.root.appending(path: ".git"), withIntermediateDirectories: true)
        #expect(throws: ImportError.insideRepository) {
            try GranolaImport(export: place.export, library: place.library)
        }
    }

    @Test func damagedLibraryStopsTheImport() async throws {
        let place = try Place()
        try place.fill()
        try FileManager.default.createDirectory(at: place.library.root, withIntermediateDirectories: true)
        try Data(repeating: 7, count: 9_000).write(to: place.library.database)
        let granola = try GranolaImport(export: place.export, library: place.library)
        #expect(throws: ImportError.couldNotCopyLibrary) { try granola.backUp() }
        #expect(try FileManager.default.contentsOfDirectory(atPath: place.library.root.appending(path: "Backups").path) == [])
    }
}
