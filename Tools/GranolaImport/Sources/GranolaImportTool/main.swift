import AppKit
import Foundation
import GoatolaStore
import GranolaImport

/// Prints counts and file names, never what a meeting says.
@main
enum Main {
    static let usage = """
        usage: granola-import <export folder> [--import] [--library <folder>]

          (nothing)   a trial run that changes nothing and prints what would be added
          --import    back up the library, then add the meetings
          --library   use another library folder instead of Goatola's own
        """

    static func main() async {
        var arguments = Array(CommandLine.arguments.dropFirst())
        let isReal = arguments.contains("--import")
        arguments.removeAll { $0 == "--import" }
        var library = StoreFolder.standard
        if let flag = arguments.firstIndex(of: "--library"), flag + 1 < arguments.count {
            library = StoreFolder(root: URL(filePath: arguments[flag + 1], directoryHint: .isDirectory))
            arguments.removeSubrange(flag...flag + 1)
        }
        guard arguments.count == 1, let folder = arguments.first, !folder.hasPrefix("-") else {
            print(usage)
            exit(2)
        }
        do {
            let granola = try GranolaImport(
                export: URL(filePath: folder, directoryHint: .isDirectory), library: library)
            let hasProblems = isReal ? try await importMeetings(granola) : try await tryOut(granola)
            exit(hasProblems ? 1 : 0)
        } catch {
            print(words(for: error))
            exit(1)
        }
    }

    private static func tryOut(_ granola: GranolaImport) async throws -> Bool {
        let report = try await granola.trial()
        show(report, isDone: false)
        print("")
        print(
            report.changesAnything
                ? "This was a trial, so nothing was changed. Quit Goatola, then run it again with --import to add them."
                : "This was a trial. There is nothing new to add.")
        return !report.problems.isEmpty
    }

    private static func importMeetings(_ granola: GranolaImport) async throws -> Bool {
        // Goatola saves whole meetings, so a change made there at the same moment could be lost.
        let isOpen = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.jaredalonzo.goatola").isEmpty
        if granola.library == .standard, isOpen {
            print("Goatola is open. Quit it, then run this again. Nothing was changed.")
            return true
        }
        let trial = try await granola.trial()
        guard trial.changesAnything else {
            show(trial, isDone: true)
            print("\nThere was nothing new to add, so nothing was changed.")
            return !trial.problems.isEmpty
        }
        if let backup = try granola.backUp() {
            print("Backed up the library to \(backup.path)\n")
        }
        do {
            let report = try await granola.run()
            show(report, isDone: true)
            return !report.problems.isEmpty
        } catch {
            print("The import stopped partway. What it added is safe. Run it again to add the rest.")
            throw error
        }
    }

    private static func show(_ report: ImportReport, isDone: Bool) {
        print("Files read: \(report.files)")
        print("\(isDone ? "Meetings added" : "Meetings to add"): \(report.new)")
        if report.new > 0 {
            print("  with a transcript: \(report.newWithTranscript)")
            print("  with a summary: \(report.newWithSummary)")
            print("  with private notes: \(report.newWithNotes)")
        }
        print("\(isDone ? "Meetings that got a missing part" : "Meetings that would get a missing part"): \(report.filledIn)")
        print("Meetings already in Goatola: \(report.alreadyThere)")
        print("Files left out: \(report.problems.count)")
        for problem in report.problems { print("  \(problem.file): \(problem.reason)") }
    }

    private static func words(for error: any Error) -> String {
        switch error {
        case ImportError.noFolder: "That export folder could not be opened."
        case ImportError.nothingToRead: "That folder has no JSON files in it."
        case ImportError.insideRepository:
            "That folder is inside a Git repository. Move it somewhere else so your meetings are never committed."
        case ImportError.couldNotCopyLibrary: "Goatola's library could not be copied, so nothing was changed."
        case SQLiteStoreError.madeByNewerVersion:
            "This library was made by a newer Goatola. Update this copy of the code, then try again."
        // The error itself may quote what was being saved.
        default: "Goatola's library could not be read or saved. Check that this Mac has free space."
        }
    }
}
