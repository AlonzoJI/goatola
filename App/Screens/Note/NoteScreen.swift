import GoatolaKit
import GoatolaLook
import SwiftUI

/// A finished note, or what is left to do before there is one.
struct NoteScreen: View {
    let meetingID: String
    @Environment(AppModel.self) private var app
    @State private var detail: MeetingDetail?
    @State private var hasLoaded = false
    @State private var hasFailed = false
    @State private var draft: NoteDraft?
    @State private var selectedID: String?
    @State private var isChoosingModel = false
    @State private var playback = Playback()

    private var rewrites: NoteRewrites { .shared }
    private var isVideo: Bool { Video.isVideo(meetingID: meetingID) }
    private var isRewriting: Bool { rewrites.running[meetingID] != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let detail, let draft {
                actions(detail, draft).frame(maxWidth: .infinity, alignment: .trailing)
                messages(draft)
                HStack(alignment: .top, spacing: 44) {
                    ScrollView {
                        // SwiftUI lets a tight headline run a little past its width, so there is room for that.
                        VStack(alignment: .leading, spacing: 40) {
                            page(detail, draft)
                            if !isVideo, !draft.isEditing {
                                VideoContext(meetingID: meetingID).frame(maxWidth: 666, alignment: .leading)
                            }
                        }
                        .padding(.bottom, 40).padding(.trailing, 20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if !detail.segments.isEmpty {
                        ScrollView {
                            NoteSourcePane(
                                detail: detail, block: selected(draft), playback: playback,
                                isRecording: app.recording != nil
                            )
                            .padding(.bottom, 40)
                        }
                        .frame(width: 280)
                    }
                }
                .scrollIndicators(.automatic)
            } else if hasFailed {
                Text("This \(isVideo ? "video" : "meeting") could not be read. Quit Goatola and open it again.").textStyle(.body)
            } else if hasLoaded {
                Text(isVideo ? "This video is not in the library." : "This meeting is not in the library.").textStyle(.body)
            }
        }
        .padding(.horizontal, 56)
        .task { await watch() }
        .onChange(of: app.recording == nil) { if app.recording != nil { playback.stop() } }
        .onDisappear {
            playback.stop()
            if let draft { Task { await draft.finishEditing() } }
        }
    }

    private func watch() async {
        let store = app.services.store
        let id = meetingID
        let draft = self.draft ?? app.draft(for: id)
        self.draft = draft
        do {
            for try await new in store.watchDetail(id) {
                detail = new
                draft.show(new?.notes?.best)
                hasLoaded = true
            }
        } catch { hasFailed = !(error is CancellationError) }
    }

    private func selected(_ draft: NoteDraft) -> NoteBlock? {
        draft.isEditing ? nil : draft.note?.blocks.first { $0.id == selectedID }
    }

    // MARK: Buttons at the top

    private func actions(_ detail: MeetingDetail, _ draft: NoteDraft) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 28) { links(detail, draft) }
            VStack(alignment: .trailing, spacing: 4) { links(detail, draft) }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func links(_ detail: MeetingDetail, _ draft: NoteDraft) -> some View {
        if draft.isEditing {
            Button { Task { await draft.finishEditing() } } label: { link("Done", .ink) }
                .keyboardShortcut(.cancelAction)
        } else {
            FolderMenu(meetingID: meetingID, folder: detail.folder)
            if isVideo {
                Button { app.page = .video(meetingID: meetingID) } label: { link("Rough notes", .gray) }
                    .help("Add to what you typed about this video")
            }
            if !detail.segments.isEmpty {
                Button { app.page = .ask(meetingID: meetingID) } label: { link("Transcript and Ask", .gray) }
            }
            if draft.note != nil {
                Button {
                    playback.stop()
                    forgetSavedFile()
                    draft.startEditing()
                } label: {
                    link("Edit", .gray)
                }
                .keyboardShortcut("e").disabled(isRewriting)
                if RewriteRules.canRewrite(detail) {
                    Button { Task { await chooseModel(draft) } } label: { link("Rewrite with another model", .gray) }
                        .disabled(isRewriting || app.finisher.work[meetingID] != nil)
                        .popover(isPresented: $isChoosingModel, arrowEdge: .bottom) {
                            if let notes = self.detail?.notes {
                                RewritePanel(notes: notes) { provider, model in
                                    isChoosingModel = false
                                    playback.stop()
                                    Task { await rewrites.rewrite(meetingID, with: provider, model: model, in: app) }
                                } onCancel: {
                                    isChoosingModel = false
                                }
                            }
                        }
                }
                Button { Task { await export(draft) } } label: { link("Save to Obsidian", .ink) }
                    .disabled(isRewriting)
            }
        }
    }

    private func link(_ name: String, _ color: Palette) -> some View {
        Text(name).textStyle(.navigation).foregroundStyle(.look(color)).contentShape(Rectangle())
    }

    /// The warning about edits must know about the one made a moment ago.
    private func chooseModel(_ draft: NoteDraft) async {
        guard await draft.saveNow() else { return }
        detail = (try? await app.services.store.detail(meetingID)) ?? detail
        isChoosingModel = true
    }

    /// "Saved as" would not be true of the changes that come next.
    private func forgetSavedFile() {
        if case .saved = app.finisher.exports[meetingID] { app.finisher.keepEditedFile(meetingID) }
    }

    private func export(_ draft: NoteDraft) async {
        guard await draft.saveNow() else { return }
        if app.settings.obsidianFolder == nil { app.settings.obsidianFolder = FolderPicker.pick() }
        await app.finisher.export(meetingID)
    }

    // MARK: What just happened

    @ViewBuilder private func messages(_ draft: NoteDraft) -> some View {
        VStack(alignment: .trailing, spacing: 8) {
            if draft.couldNotSave {
                Text("Your edits are not saved yet. Goatola keeps trying.").textStyle(.body)
            }
            if let provider = rewrites.running[meetingID] {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Writing a new note with \(provider == .compatible ? "the other model" : provider.displayName). This one stays until it is ready.")
                        .textStyle(.body)
                }
            } else if let failure = rewrites.failures[meetingID] {
                HStack(spacing: 12) {
                    Text(failure).textStyle(.body)
                    Button("Dismiss") { rewrites.dismissFailure(meetingID) }
                }
            }
            switch app.finisher.exports[meetingID] {
            case .saved(let path):
                Text(verbatim: "Saved as \(URL(filePath: path).lastPathComponent)").textStyle(.detail)
                    .foregroundStyle(.look(.gray))
            case .failed(let reason): Text(reason).textStyle(.body)
            case .editedElsewhere:
                HStack(spacing: 12) {
                    Text("This file was edited in Obsidian.").textStyle(.body)
                    Button("Replace it") { Task { await app.finisher.export(meetingID, replaceEdited: true) } }
                    Button("Keep the edited file") { app.finisher.keepEditedFile(meetingID) }
                }
            case nil: EmptyView()
            }
        }
        .buttonStyle(.look(.quiet, size: .regular))
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    // MARK: The page

    @ViewBuilder private func page(_ detail: MeetingDetail, _ draft: NoteDraft) -> some View {
        if draft.isEditing {
            NoteEditor(title: detail.meeting.title, draft: draft)
        } else if let note = draft.note {
            VStack(alignment: .leading, spacing: 26) {
                TwoToneHeadline(detail.meeting.title, detail: note.summary).frame(maxWidth: 640, alignment: .leading)
                if note.blocks.isEmpty {
                    Text("There was too little said or typed to write a note.").textStyle(.body)
                }
                lines(note, draft)
            }
        } else {
            unfinished(detail)
        }
    }

    private func lines(_ note: NoteDocument, _ draft: NoteDraft) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(NoteLineContent.lines(in: note)) { line in
                NoteLine(line, selectedBlockID: selectedID) { block in
                    playback.stop()
                    selectedID = selectedID == block.id ? nil : block.id
                } onToggle: { block, isDone in
                    // A tick while a new note is on its way would be thrown away with this one.
                    guard !isRewriting else { return }
                    forgetSavedFile()
                    draft.setDone(isDone, block.id)
                }
                .padding(.top, line.kind == .heading ? 16 : 0)
            }
        }
        .frame(maxWidth: 666, alignment: .leading)
    }

    // MARK: Before there is a note

    private func unfinished(_ detail: MeetingDetail) -> some View {
        VStack(alignment: .leading, spacing: 26) {
            TwoToneHeadline(detail.meeting.title, detail: state(detail.meeting.status))
                .frame(maxWidth: 640, alignment: .leading)
            if app.finisher.work[meetingID] == nil {
                if let failure = app.finisher.failures[meetingID] {
                    Text(failure).textStyle(.body).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 640, alignment: .leading)
                }
                HStack(spacing: 8) {
                    if app.finisher.needsSpeechModel.contains(meetingID) {
                        Button("Open Setup") { app.page = .setup }.buttonStyle(.look(.main, size: .regular))
                        retry(detail.meeting.status).buttonStyle(.look(.quiet, size: .regular))
                    } else {
                        retry(detail.meeting.status).buttonStyle(.look(.main, size: .regular))
                    }
                }
            } else {
                ProgressView().controlSize(.small).accessibilityLabel(state(detail.meeting.status) ?? "")
            }
            VStack(alignment: .leading, spacing: 10) {
                ForEach(detail.notes?.raw.lines ?? []) { line in
                    Text(verbatim: line.text).textStyle(.note).padding(.leading, CGFloat(line.indent) * 28)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: 666, alignment: .leading)
        }
    }

    private func state(_ status: MeetingStatus) -> String? {
        switch app.finisher.work[meetingID] {
        case .transcribing: return "Finishing the transcript."
        case .writing: return "Writing the note."
        case nil: break
        }
        return switch status {
        case .recording: app.recording?.id == meetingID ? "Recording now." : "The transcript is not finished yet."
        case .interrupted: "Goatola closed while this was recording. What it heard is safe."
        case .transcribing: "The transcript is not finished yet."
        case .transcribed: "The transcript is ready."
        case .writing, .noteFailed: "The note was not written. Your notes and the transcript are safe."
        case .finished: nil
        }
    }

    @ViewBuilder private func retry(_ status: MeetingStatus) -> some View {
        switch status {
        case .interrupted: Button("Finish the transcript") { Task { await app.finisher.transcribe(meetingID, thenWrite: false) } }
        // A full disk can keep the library from hearing that the recording stopped.
        case .recording where app.recording?.id == meetingID: EmptyView()
        case .transcribing, .recording: Button("Try again") { Task { await app.finisher.transcribe(meetingID, thenWrite: true) } }
        case .transcribed: Button("Write the note") { Task { await app.finisher.write(meetingID) } }
        case .writing, .noteFailed: Button("Try again") { Task { await app.finisher.write(meetingID) } }
        case .finished: EmptyView()
        }
    }
}
