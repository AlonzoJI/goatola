import GoatolaKit
import GoatolaLook
import SwiftUI

/// A plain stand-in. Stage 4 replaces it.
struct LiveScreen: View {
    @Bindable var recording: Recording
    @Environment(AppModel.self) private var app
    @State private var title = ""
    @State private var templates: [Template] = []
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            controls
            ForEach(messages, id: \.self) { Text($0).textStyle(.body) }
            HStack(alignment: .top, spacing: 32) {
                TextEditor(text: $recording.notesText)
                    .textStyle(.roughNote)
                    .scrollContentBackground(.hidden)
                    .focused($isTyping)
                    .accessibilityLabel("Rough notes")
                    .overlay(alignment: .topLeading) {
                        if recording.notesText.isEmpty {
                            Text("Type rough notes here").textStyle(.roughNote).foregroundStyle(.look(.gray))
                                .padding(.leading, 5).allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                    .frame(maxWidth: .infinity)
                transcript.frame(maxWidth: .infinity)
            }
            watching
        }
        .padding(.horizontal, 56).padding(.bottom, 32)
        .task {
            title = recording.meeting.title
            isTyping = true
            templates = (try? await app.services.store.templates()) ?? []
        }
        .onChange(of: recording.meeting.title) { title = recording.meeting.title }
        .onDisappear { Task { await recording.rename(title) } }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            TextField("Title", text: $title).textFieldStyle(.plain).textStyle(.row)
                .onSubmit { Task { await recording.rename(title) } }
            if recording.template?.myPart == .askEachTime {
                Picker("Your part", selection: part) {
                    Text("Your part").tag(MyPart?.none)
                    Text("Interviewer").tag(MyPart?.some(.interviewer))
                    Text("Candidate").tag(MyPart?.some(.candidate))
                }
                .labelsHidden().fixedSize()
            }
            Picker("Template", selection: template) {
                ForEach(templates) { Text($0.name).tag($0.id) }
            }
            .labelsHidden().fixedSize()
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                Text(LookFormat.clock(recording.time.ms)).textStyle(.barClock)
            }
            Button(recording.isPaused ? "Resume" : "Pause") {
                Task { recording.isPaused ? await recording.resume() : await recording.pause() }
            }
            .buttonStyle(.look(.quiet, size: .regular)).disabled(recording.isStopping)
            Button("Stop recording") {
                Task {
                    await recording.rename(title)
                    await app.stopRecording()
                }
            }
            .buttonStyle(.look(.main, size: .regular)).disabled(recording.isStopping)
        }
    }

    private var transcript: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(recording.segments) { TranscriptLine(source: $0.source, startMs: $0.startMs, text: $0.bestText) }
                ForEach(AudioSource.allCases, id: \.self) { source in
                    if let draft = recording.drafts[source] {
                        TranscriptLine(source: source, startMs: draft.startMs, text: draft.text).opacity(0.6)
                    }
                }
                if recording.segments.isEmpty, recording.drafts.isEmpty {
                    Text("Words show up here as people talk.").textStyle(.transcript).foregroundStyle(.look(.gray))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .defaultScrollAnchor(.bottom)
    }

    private var watching: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(recording.screens) { screen in
                        VStack(spacing: 4) {
                            AsyncImage(url: screen.imagePath.map { URL(filePath: $0) }) { $0.resizable().scaledToFit() } placeholder: { Color.look(.faint) }
                                .frame(width: 120, height: 74)
                                .accessibilityLabel("Screen saved at \(LookFormat.clock(screen.atMs))")
                            Button("Delete") { Task { await recording.delete(screen) } }.buttonStyle(.plain).textStyle(.event)
                        }
                    }
                }
            }
            HStack(spacing: 12) {
                if let window = recording.window {
                    Text("Watching \(window.title).").textStyle(.label).lineLimit(1)
                    Text(recording.screens.count == 1 ? "1 screen saved." : "\(recording.screens.count) screens saved.")
                        .textStyle(.body).foregroundStyle(.look(.gray))
                    Button("Stop watching") { Task { await recording.stopWatching() } }
                } else {
                    Button("Watch a window") { Task { await recording.watchWindow() } }
                }
            }
            .buttonStyle(.look(.quiet, size: .regular)).disabled(recording.isStopping)
        }
        .frame(maxHeight: recording.screens.isEmpty ? 44 : 150)
    }

    private var messages: [String] {
        var messages: [String] = []
        if recording.problems.contains(.micDenied) {
            messages.append("Goatola can’t use the mic, so your side is not being recorded. Turn it on in System Settings.")
        } else if recording.lostTracks.contains(.mic) {
            messages.append("The mic stopped working. The other side is still recording and Goatola keeps trying.")
        }
        if recording.lostTracks.contains(.system) {
            messages.append("The call’s sound stopped coming in. Your mic is still recording and Goatola keeps trying.")
        }
        if recording.problems.contains(.modelUnavailable) {
            messages.append("There is no live transcript because the speech model is not on this Mac. The audio is being recorded.")
        }
        if recording.problems.contains(.diskFull) {
            messages.append("This Mac is out of space, so new audio is not being saved. Free some space now.")
        } else if recording.problems.contains(.saveFailed) {
            messages.append("Some of this meeting could not be saved yet. Goatola keeps trying.")
        }
        if recording.problems.contains(.systemAudioSilent) {
            messages.append("Goatola can’t hear the call. Turn on system audio recording for Goatola in System Settings.")
        }
        if let notice = recording.notice { messages.append(notice) }
        return messages
    }

    private var part: Binding<MyPart?> {
        Binding { recording.meeting.myPart } set: { part in Task { await recording.choose(part) } }
    }

    private var template: Binding<String> {
        Binding {
            recording.template?.templateID ?? ""
        } set: { id in
            Task {
                guard let version = try? await app.services.store.templateVersions(id).first else { return }
                await recording.choose(version)
            }
        }
    }
}
