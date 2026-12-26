import AppKit
import SwiftUI
import Testing

/// The live meeting and a video share this editor.
@MainActor
struct RoughNotesEditorTests {
    @Observable final class Owner { var text = "pricing" }

    private struct Page: View {
        @Bindable var owner: Owner
        var body: some View { RoughNotesEditor(text: $owner.text, scale: 1) }
    }

    @Test func typingReachesTheOwnerAndOutsideChangesReachTheEditor() async throws {
        let owner = Owner()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 400), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = NSHostingView(rootView: Page(owner: owner))
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let editor = try #require(Self.editor(in: host))
        #expect(editor.string == "pricing")
        #expect(editor.selectedRange().location == 7)

        editor.insertNewline(nil)
        editor.insertText("no number", replacementRange: editor.selectedRange())
        editor.insertTab(nil)
        #expect(owner.text == "pricing\n\tno number")
        try await Task.sleep(for: .milliseconds(50))
        host.layoutSubtreeIfNeeded()
        // The change coming back around must not move the cursor.
        #expect(editor.string == owner.text && editor.selectedRange().location == editor.string.utf16.count)

        owner.text = "changed"
        for _ in 0..<100 where editor.string != "changed" {
            try await Task.sleep(for: .milliseconds(10))
            host.layoutSubtreeIfNeeded()
        }
        #expect(editor.string == "changed" && owner.text == "changed")
    }

    private static func editor(in view: NSView) -> NotesTextView? {
        view as? NotesTextView ?? view.subviews.lazy.compactMap(editor).first
    }
}
