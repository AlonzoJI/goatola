import GoatolaKit
import GoatolaLook
import SwiftUI

/// A plain stand-in. Stage 4 replaces it.
struct NoteScreen: View {
    let meetingID: String
    @Environment(AppModel.self) private var app
    @State private var detail: MeetingDetail?
    @State private var hasLoaded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if let detail {
                    TwoToneHeadline("\(detail.meeting.title).", detail: detail.notes?.best?.summary)
                    status(detail)
                    if let note = detail.notes?.best {
                        note.blocks.isEmpty
                            ? Text("Nothing was said or typed, so there is nothing to write.").textStyle(.body) : nil
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(NoteLineContent.lines(in: note)) { NoteLine($0, onSelect: { _ in }) }
                        }
                        export
                    }
                    if let raw = detail.notes?.raw, !raw.lines.isEmpty {
                        section("What you typed", isOpen: detail.notes?.best == nil) {
                            ForEach(raw.lines) { line in
                                Text(verbatim: line.text).textStyle(.note).padding(.leading, CGFloat(line.indent) * 28)
                            }
                        }
                    }
                    if !detail.segments.isEmpty {
                        section("Transcript", isOpen: detail.notes?.best == nil) {
                            ForEach(detail.segments) {
                                TranscriptLine(source: $0.source, startMs: $0.startMs, text: $0.bestText)
                            }
                        }
                    }
                } else if hasLoaded {
                    Text("This meeting is not in the library.").textStyle(.body)
                }
            }
            .padding(56)
            .frame(maxWidth: 860, alignment: .leading)
        }
        .task {
            do {
                for try await new in app.services.store.watchDetail(meetingID) {
                    detail = new
                    hasLoaded = true
                }
            } catch { hasLoaded = true }
        }
    }

    @ViewBuilder private func status(_ detail: MeetingDetail) -> some View {
        let work = app.finisher.work[meetingID]
        VStack(alignment: .leading, spacing: 12) {
            if let words = words(detail.meeting.status, work) {
                HStack(spacing: 10) {
                    if work != nil { ProgressView().controlSize(.small) }
                    Text(words).textStyle(.body)
                }
            }
            if work == nil {
                switch detail.meeting.status {
                case .interrupted:
                    Button("Try again") { Task { await app.finisher.transcribe(meetingID, thenWrite: false) } }
                case .transcribing:
                    Button("Try again") { Task { await app.finisher.transcribe(meetingID, thenWrite: true) } }
                case .transcribed: Button("Write the note") { Task { await app.finisher.write(meetingID) } }
                case .noteFailed: Button("Try again") { Task { await app.finisher.write(meetingID) } }
                case .recording, .writing, .finished: EmptyView()
                }
            }
        }
        .buttonStyle(.look(.main, size: .regular))
    }

    private func words(_ status: MeetingStatus, _ work: Finisher.Work?) -> String? {
        switch work {
        case .transcribing: return "Finishing the transcript."
        case .writing: return "Writing the note."
        case nil: break
        }
        if let failure = app.finisher.failures[meetingID] { return failure }
        return switch status {
        case .interrupted: "Goatola closed while this was recording. The transcript is waiting to be finished."
        case .transcribing: "The transcript is not finished yet."
        case .transcribed: "The transcript is ready."
        case .noteFailed: "The note was not written. Your notes and the transcript are safe."
        case .recording, .writing, .finished: nil
        }
    }

    @ViewBuilder private var export: some View {
        HStack(spacing: 12) {
            if case .editedElsewhere = app.finisher.exports[meetingID] {
                Text("This file was edited in Obsidian.").textStyle(.body)
                Button("Replace it") { Task { await app.finisher.export(meetingID, replaceEdited: true) } }
                Button("Keep the edited file") { app.finisher.keepEditedFile(meetingID) }
            } else {
                Button("Save to Obsidian") {
                    if app.settings.obsidianFolder == nil { app.settings.obsidianFolder = FolderPicker.pick() }
                    Task { await app.finisher.export(meetingID) }
                }
                switch app.finisher.exports[meetingID] {
                case .saved(let path): Text("Saved as \(URL(filePath: path).lastPathComponent)").textStyle(.body)
                case .failed(let reason): Text(reason).textStyle(.body)
                case .editedElsewhere, nil: EmptyView()
                }
            }
        }
        .buttonStyle(.look(.quiet, size: .regular))
    }

    private func section(_ name: String, isOpen: Bool, @ViewBuilder _ content: @escaping () -> some View) -> some View {
        Expandable(name: name, isOpen: isOpen, content: content).id("\(name) \(isOpen)")
    }
}

private struct Expandable<Content: View>: View {
    let name: String
    @State var isOpen: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        DisclosureGroup(isExpanded: $isOpen) {
            LazyVStack(alignment: .leading, spacing: 10) { content() }.padding(.top, 10)
        } label: {
            Text(name).textStyle(.label)
        }
    }
}
