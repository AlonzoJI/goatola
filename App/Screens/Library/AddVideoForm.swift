import AppKit
import GoatolaKit
import GoatolaLook
import GoatolaVideos
import SwiftUI

/// Paste a link and press Add. When YouTube does not give the captions, the transcript can be pasted instead.
struct AddVideoForm: View {
    @Bindable var adding: VideoAdding
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @LookScale private var scale
    @State private var copied: CopiedLink?
    @FocusState private var focus: Field?

    private enum Field { case link, transcript }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // One field for both, because two would each claim the cursor.
            let row =
                scale > 1.6
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            row {
                linkField
                linkButtons
            }
            if adding.isLoading {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Getting the video from YouTube.").textStyle(.body)
                }
                .accessibilityElement(children: .combine)
            } else {
                if let copied, adding.problem == nil { offer(copied) }
                if let problem = adding.problem { failure(problem) }
                if adding.offersPaste { paste }
            }
        }
        .frame(maxWidth: 760 * scale, alignment: .leading)
        .onExitCommand { adding.close() }
        .task {
            // The field can't take the cursor until it is in the window.
            try? await Task.sleep(for: .milliseconds(50))
            focus = .link
            copied = await CopiedLink.find(on: adding.clipboard)
        }
        // The field is off while the video loads, which takes the cursor away.
        .onChange(of: adding.isLoading) {
            if !adding.isLoading { focus = adding.offersPaste ? .transcript : .link }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { copied = await CopiedLink.find(on: adding.clipboard) }
        }
    }

    private var linkField: some View {
        LibraryField(prompt: "Paste a YouTube link", text: $adding.link, isFocused: focus == .link)
            .focused($focus, equals: .link)
            .onSubmit { adding.add(in: app) }
            .disabled(adding.isLoading)
    }

    private var linkButtons: some View {
        HStack(spacing: 8) {
            Button("Add") { adding.add(in: app) }
                .buttonStyle(.look(.main, size: .regular)).disabled(!adding.canAdd)
                .accessibilityLabel("Add the video")
            Button("Cancel") { if adding.isLoading { adding.cancel() } else { adding.close() } }
                .buttonStyle(.look(.quiet, size: .regular))
        }
        .fixedSize()
    }

    // MARK: The clipboard

    @ViewBuilder private func offer(_ copied: CopiedLink) -> some View {
        switch copied {
        case .video(let link) where link != adding.link:
            offer("You copied \(link)", button: "Add the copied video") { use(link) }
        case .unread where adding.link.isEmpty:
            offer("You copied a web link.", button: "Add the copied link") {
                if let link = CopiedLink.read(adding.clipboard) {
                    use(link)
                } else {
                    self.copied = nil
                    app.notice = "The link you copied is not a YouTube video, or macOS did not let Goatola read it. Paste it into the box instead."
                }
            }
        case .video, .unread: EmptyView()
        }
    }

    private func offer(_ words: String, button: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 16) {
            Text(verbatim: words).textStyle(.body).foregroundStyle(.look(.gray)).lineLimit(1).truncationMode(.middle)
            Button(button, action: action).buttonStyle(.look(.quiet, size: .regular)).fixedSize()
        }
    }

    private func use(_ link: String) {
        adding.link = link
        adding.add(in: app)
    }

    // MARK: When it fails

    private func failure(_ problem: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(problem).textStyle(.body).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            Button("Try again") { adding.add(in: app) }.buttonStyle(.look(.quiet, size: .regular))
        }
    }

    private var paste: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Or paste the transcript instead").textStyle(.label).accessibilityAddTraits(.isHeader)
            Text("On YouTube, open the description under the video and choose Show transcript. Copy all of it with its times.")
                .textStyle(.body).foregroundStyle(.look(.gray)).fixedSize(horizontal: false, vertical: true)
            TextEditor(text: $adding.transcript)
                .textStyle(.body).foregroundStyle(.look(.ink))
                .scrollContentBackground(.hidden)
                .focused($focus, equals: .transcript)
                .padding(.horizontal, 11).padding(.vertical, 10)
                .frame(height: 150 * min(scale, 1.6))
                .modifier(LibraryFieldBox(isFocused: focus == .transcript))
                .accessibilityLabel("Transcript from YouTube")
            HStack(spacing: 8) {
                Button("Add with this transcript") { adding.add(withTranscript: true, in: app) }
                    .buttonStyle(.look(.main, size: .regular))
                    .disabled(!adding.canAdd || adding.transcript.allSatisfy(\.isWhitespace))
                if let id = VideoLink.videoID(in: adding.link) {
                    Button("Open the video") { openURL(Video.link(to: id)) }
                        .buttonStyle(.look(.quiet, size: .regular))
                }
            }
        }
        .padding(.top, 6)
    }
}

/// The one-line field in Library, with a prompt in the app's own gray.
struct LibraryField: View {
    let prompt: String
    @Binding var text: String
    let isFocused: Bool

    var body: some View {
        TextField(prompt, text: $text, prompt: Text(verbatim: ""))
            .textFieldStyle(.plain).textStyle(.control).foregroundStyle(.look(.ink))
            .background(alignment: .leading) {
                if text.isEmpty {
                    Text(prompt).textStyle(.control).foregroundStyle(.look(.gray))
                        .lineLimit(1).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .modifier(LibraryFieldBox(isFocused: isFocused))
            .accessibilityLabel(prompt)
    }
}

private struct LibraryFieldBox: ViewModifier {
    let isFocused: Bool

    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: 8).fill(.look(.controlFill)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.look(isFocused ? .ink : .controlBorder)))
    }
}
