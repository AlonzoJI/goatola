import Foundation
import GoatolaKit

/// Where Goatola keeps everything on disk.
public struct StoreFolder: Sendable, Hashable {
    public let root: URL

    /// `~/Library/Application Support/Goatola`
    public static let standard = StoreFolder(
        root: URL.applicationSupportDirectory.appending(path: "Goatola", directoryHint: .isDirectory))

    public init(root: URL) {
        self.root = root
    }

    public var database: URL { root.appending(path: "goatola.sqlite") }
    var recordings: URL { root.appending(path: "Recordings", directoryHint: .isDirectory) }

    /// Use this for `Meeting.audioPath`, so cleanup can remove the whole folder.
    public func recording(for meetingID: String) -> URL {
        recordings.appending(path: meetingID, directoryHint: .isDirectory)
    }

    /// Use this for `WindowWatcher.start(saveTo:)`.
    public func screens(for meetingID: String) -> URL {
        recording(for: meetingID).appending(path: "Screens", directoryHint: .isDirectory)
    }

    /// Creates the folder so that only Jared's account can open it.
    func create() throws {
        try FileManager.default.createDirectory(at: recordings, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
    }

    /// Deletes a meeting's audio. A folder outside `Recordings` loses only the audio files,
    /// because something else may be kept there.
    func removeAudio(at path: String) throws {
        let folder = URL(filePath: path, directoryHint: .isDirectory)
        if isInsideRecordings(folder) {
            try Self.remove(folder)
        } else {
            for source in AudioSource.allCases { try Self.remove(RecordingFiles.url(for: source, in: folder)) }
        }
    }

    private func isInsideRecordings(_ folder: URL) -> Bool {
        let parent = recordings.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        let child = folder.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        return child.count > parent.count && child.starts(with: parent)
    }

    /// A file that is already gone counts as removed.
    static func remove(_ url: URL) throws {
        do {
            try FileManager.default.removeItem(at: url)
        } catch CocoaError.fileNoSuchFile {}
    }
}
