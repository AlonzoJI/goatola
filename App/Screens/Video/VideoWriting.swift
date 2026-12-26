import GoatolaKit
import GoatolaLook
import SwiftUI

/// The buttons under the rough notes, and why the last try did not work.
struct VideoWriting: View {
    let detail: MeetingDetail
    let draft: RoughDraft
    let isWriting: Bool
    /// Returns once a template that was just chosen is saved.
    let templateIsSaved: () async -> Void
    @Environment(AppModel.self) private var app
    @State private var isStarting = false
    @State private var isAsking = false

    private var hasNote: Bool { detail.notes?.best != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if draft.couldNotSave {
                words("Your notes are not saved yet. Goatola keeps trying.")
            } else if !isWriting, let problem {
                words(problem)
            }
            if isWriting {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    words("Writing the note. What you type now waits for the next rewrite.")
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { buttons }
                VStack(alignment: .leading, spacing: 8) { buttons }
            }
        }
        .alert("Rewrite this note?", isPresented: $isAsking) {
            Button("Rewrite and lose my edits", role: .destructive) { Task { await rewrite() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your edits to the finished note will be lost when the new one is ready. Your rough notes stay.")
        }
    }

    @ViewBuilder private var buttons: some View {
        if !isWriting {
            Button(hasNote ? "Rewrite the note" : "Write the note") {
                isStarting = true
                Task {
                    await start()
                    isStarting = false
                }
            }
            .buttonStyle(.look(.main, size: .regular))
            .keyboardShortcut(.return)
            .disabled(isStarting)
        }
        if hasNote || isWriting {
            Button("Open the note") { app.page = .note(meetingID: detail.id) }
                .buttonStyle(.look(.quiet, size: .regular))
        }
    }

    private func words(_ text: String) -> some View {
        Text(text).textStyle(.body).fixedSize(horizontal: false, vertical: true)
    }

    private var problem: String? {
        if let failure = NoteRewrites.shared.failures[detail.id] ?? app.finisher.failures[detail.id] { return failure }
        return detail.meeting.status == .noteFailed
            ? "The note was not written. Your notes and the transcript are safe." : nil
    }

    // MARK: Writing

    private func start() async {
        guard await app.saveRoughDraft(detail.id) else { return }
        await templateIsSaved()
        guard hasNote else {
            app.page = .note(meetingID: detail.id)
            // Goes on after this page is gone.
            Task { await app.finisher.write(detail.id) }
            return
        }
        // An edit made a moment ago on the note's own page counts too.
        guard await app.draft(for: detail.id).saveNow() else { return }
        let latest = (try? await app.services.store.detail(detail.id)) ?? detail
        if latest.notes?.edited == nil { await rewrite() } else { isAsking = true }
    }

    private func rewrite() async {
        let provider = app.settings.provider
        app.page = .note(meetingID: detail.id)
        Task { await NoteRewrites.shared.rewrite(detail.id, with: provider, model: app.settings.model(for: provider), in: app) }
    }
}
