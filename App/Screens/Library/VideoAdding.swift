import AppKit
import GoatolaKit
import GoatolaVideos
import Observation
import SwiftUI

/// A video on its way into the library. It keeps going when the page is closed.
@MainActor @Observable
final class VideoAdding {
    static let shared = VideoAdding()

    var isOpen = false
    var link = "" {
        didSet {
            guard link != oldValue else { return }
            // What went wrong was about the other link.
            problem = nil
            offersPaste = false
        }
    }
    /// The transcript copied from under the video.
    var transcript = ""
    private(set) var isLoading = false
    private(set) var problem: String?
    /// True once YouTube has not given the captions for this link.
    private(set) var offersPaste = false

    let clipboard: NSPasteboard
    private var task: Task<Void, Never>?

    init(clipboard: NSPasteboard = .general) { self.clipboard = clipboard }

    var canAdd: Bool { !isLoading && !link.allSatisfy(\.isWhitespace) }

    /// Pass true to use the pasted transcript and not ask YouTube for the captions.
    func add(withTranscript: Bool = false, in app: AppModel) {
        guard canAdd else { return }
        isLoading = true
        problem = nil
        task = Task {
            do {
                try await app.addVideo(link, pasted: withTranscript ? transcript : nil)
                guard !Task.isCancelled else { return }
                close()
            } catch {
                guard !Task.isCancelled else { return }
                isLoading = false
                problem = AppModel.videoWords(for: error)
                if let error = error as? VideoFetchError, error != .notALink { offersPaste = true }
                AccessibilityNotification.Announcement(problem ?? "").post()
            }
        }
    }

    func cancel() {
        task?.cancel()
        isLoading = false
    }

    func close() {
        cancel()
        isOpen = false
        link = ""
        transcript = ""
        problem = nil
        offersPaste = false
    }
}

/// A link on the clipboard that could be a video.
enum CopiedLink: Equatable {
    case video(String)
    /// macOS says there is a web link but asks Jared before Goatola may read it, so that waits for a press.
    case unread

    @MainActor static func find(on clipboard: NSPasteboard) async -> CopiedLink? {
        switch clipboard.accessBehavior {
        case .alwaysAllow: return read(clipboard).map(CopiedLink.video)
        case .alwaysDeny: return nil
        case .default, .ask:
            return await hasWebLink(clipboard.name) ? .unread : nil
        @unknown default: return nil
        }
    }

    /// Asks macOS what kind of text it is, which reads nothing.
    nonisolated static func hasWebLink(_ name: NSPasteboard.Name) async -> Bool {
        let found = try? await NSPasteboard(name: name).detectedPatterns(for: [\.probableWebURL])
        return found?.isEmpty == false
    }

    /// Nil when it is anything but a link to a YouTube video.
    @MainActor static func read(_ clipboard: NSPasteboard) -> String? {
        guard let text = clipboard.string(forType: .string) else { return nil }
        return VideoLink.videoID(in: text) == nil ? nil : text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
