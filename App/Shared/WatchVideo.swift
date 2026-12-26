import AppKit
import SwiftUI

/// Every link that opens YouTube goes through here. Goatola records what this Mac plays, so during a recording a video
/// would be written down as something a guest said.
@MainActor @Observable
final class VideoOpener {
    /// Waits for Jared to say yes, because a meeting is recording.
    private(set) var waiting: URL?
    private let open: (URL) -> Void

    init(open: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) }) { self.open = open }

    func watch(_ url: URL, isRecording: Bool) {
        if isRecording { waiting = url } else { open(url) }
    }

    func openAnyway() {
        if let waiting { open(waiting) }
        waiting = nil
    }

    func cancel() { waiting = nil }
}

extension AppModel {
    func watch(_ url: URL) { videoOpener.watch(url, isRecording: recording != nil) }
}

/// Asks before a video plays into a recording.
struct AsksBeforeWatching: ViewModifier {
    let opener: VideoOpener

    func body(content: Content) -> some View {
        content.alert(
            "Open the video while you record?",
            isPresented: Binding { opener.waiting != nil } set: { if !$0 { opener.cancel() } }
        ) {
            Button("Open anyway") { opener.openAnyway() }
            Button("Cancel", role: .cancel) { opener.cancel() }
        } message: {
            Text("Its sound will be in your recording, and the transcript will show it as a guest talking. Mute it or wait until you stop.")
        }
    }
}
