import GoatolaAsk
import GoatolaKit
import GoatolaLook
import SwiftUI

/// What was asked, what was heard and a place to ask more.
struct AskColumn: View {
    let detail: MeetingDetail
    let recording: Recording?
    let ask: AskSession
    /// Shows a moment in the transcript.
    let onShow: (_ atMs: Int, _ segmentID: Segment.ID?) -> Void

    @Environment(AppModel.self) private var app
    @AppStorage("askSearchesWeb") private var searchesWeb = true
    @State private var question = ""
    /// The newest answer stays in view when an answer arrives or the window changes.
    @State private var answersPosition = ScrollPosition(edge: .bottom)
    @FocusState private var isTyping: Bool
    @LookScale private var scale

    var body: some View {
        Group {
            if ask.isOpen {
                ViewThatFits(in: .vertical) {
                    VStack(alignment: .leading, spacing: 20) {
                        ScrollView { answers }
                            .defaultScrollAnchor(.bottom)
                            .defaultScrollAnchor(.top, for: .alignment)
                            .scrollPosition($answersPosition)
                            .onScrollGeometryChange(for: CGSize.self) {
                                CGSize(width: $0.contentSize.height, height: $0.containerSize.height)
                            } action: { _, _ in
                                answersPosition.scrollTo(edge: .bottom)
                            }
                            .frame(minHeight: 120, idealHeight: 120, maxHeight: .infinity)
                        form
                    }
                    // With very large text the form alone can fill the column, so everything scrolls.
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            answers
                            form
                        }
                    }
                    .defaultScrollAnchor(.bottom, for: .initialOffset)
                }
            } else {
                AskHeadline("Ask is closed.", detail: "In a real interview, it opens after you stop recording.")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Ask")
    }

    private var prompt: String { detail.video == nil ? "Ask about this meeting" : "Ask about this video" }

    /// Attached videos were asked too, so they are named when there are any.
    private var missing: String {
        if detail.video != nil { return "The video does not answer this." }
        return detail.contextVideos.isEmpty
            ? "The meeting does not answer this." : "The meeting and its videos do not answer this."
    }

    // MARK: Answers

    private var answers: some View {
        VStack(alignment: .leading, spacing: 30) {
            ForEach(ask.questions) { question in
                AnswerView(
                    question: question, suggestions: ask.searchSuggestions[question.id],
                    notes: notes(for: question), onShow: onShow, onOpenNotes: openNotes)
            }
            if let pending = ask.pending {
                AskHeadline(pending.question, detail: "Looking for an answer.")
            } else if let waiting = ask.waitingToSearch {
                VStack(alignment: .leading, spacing: 12) {
                    AskHeadline(waiting.question, detail: "\(missing) Search the web with these exact words?")
                    HStack(spacing: 8) {
                        Button("Search the web") { Task { await ask.searchForHeard() } }
                        Button("Don’t search") { ask.leaveHeard() }
                    }
                    .buttonStyle(.look(.quiet, size: .regular))
                }
            } else if let failure = ask.failure {
                VStack(alignment: .leading, spacing: 9) {
                    AskHeadline(failure.asked.question)
                    FailureWords(failure.error) { Task { await ask.tryAgain() } }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func notes(for question: Question) -> AnswerView.Notes? {
        guard question.answer != nil, !question.sources.isEmpty else { return nil }
        if ask.isInNotes(question) { return .added(later: ask.addsToNoteLater) }
        guard ask.canAddToNotes else { return nil }
        return .canAdd(failed: ask.notAdded == question.id) {
            Task { await ask.addToNotes(question) }
        }
    }

    private func openNotes() { app.page = recording == nil ? .note(meetingID: detail.id) : .live }

    // MARK: Asking

    private var form: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(ask.suggestions, id: \.self) { heard in
                Button {
                    send(heard.text, heardAtMs: heard.atMs)
                } label: {
                    Text(verbatim: heard.text).lineLimit(1)
                }
                .buttonStyle(.look(.quiet, size: .regular))
                .disabled(ask.pending != nil)
                .help(heard.text)
                .accessibilityLabel(Text(verbatim: "Ask what was heard at \(LookFormat.clock(heard.atMs)). \(heard.text)"))
            }
            HStack(spacing: 8) {
                TextField("", text: $question)
                    .textFieldStyle(.plain)
                .accessibilityLabel(prompt)
                // The usual prompt ignores its color on macOS.
                .background(alignment: .leading) {
                    if question.isEmpty {
                        Text(prompt).foregroundStyle(.look(.gray)).lineLimit(1)
                            .accessibilityHidden(true)
                    }
                }
                .textStyle(LookTextStyle.popoverRow.weight(.regular))
                .focused($isTyping)
                .onSubmit { send(question) }
                .padding(.horizontal, 22)
                .frame(minHeight: 50 * scale)
                .background(Capsule(style: .circular).fill(.look(.quietButton)))
                Button("Ask") { send(question) }
                    .buttonStyle(.look(.main, size: .field)).fixedSize()
                    .disabled(ask.pending != nil)
            }
            if MeetingAskAgent.canSearchWeb(app.settings.provider) {
                Toggle("Search the web too", isOn: $searchesWeb)
                    .toggleStyle(.lookCheckbox()).textStyle(.body).frame(minHeight: 32 * scale)
            } else {
                Text("This model answers from the meeting only.").textStyle(.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if recording != nil {
                Text("In a real interview, Ask opens after you stop recording.")
                    .textStyle(.detail).foregroundStyle(.look(.gray))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(.look(.ink))
    }

    private func send(_ text: String, heardAtMs: Int? = nil) {
        guard ask.pending == nil else { return }
        guard !text.allSatisfy(\.isWhitespace) else { return isTyping = true }
        if heardAtMs == nil { question = "" }
        let searchWeb = searchesWeb && MeetingAskAgent.canSearchWeb(app.settings.provider)
        Task {
            await ask.ask(text, heardAtMs: heardAtMs, searchWeb: searchWeb)
        }
    }
}
