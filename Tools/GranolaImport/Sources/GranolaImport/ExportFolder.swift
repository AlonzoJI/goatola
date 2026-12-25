import Foundation

enum ExportFolder {
    /// Every JSON file directly inside, in the same order each time.
    static func files(in folder: URL) throws(ImportError) -> [URL] {
        guard
            let found = try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        else { throw .noFolder }
        let files = found.filter { $0.pathExtension.lowercased() == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard !files.isEmpty else { throw .nothingToRead }
        return files
    }

    /// Meetings inside a repository are one `git add` away from being shared.
    static func isInsideRepository(_ folder: URL) -> Bool {
        var folder = folder.resolvingSymlinksInPath().standardizedFileURL
        while folder.path != "/" {
            if FileManager.default.fileExists(atPath: folder.appending(path: ".git").path) { return true }
            folder.deleteLastPathComponent()
        }
        return false
    }
}

public enum ImportError: Error, Equatable {
    case noFolder
    case nothingToRead
    case insideRepository
    case couldNotCopyLibrary
}
