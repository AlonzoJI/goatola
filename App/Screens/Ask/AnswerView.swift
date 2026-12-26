import GoatolaKit
import GoatolaLook
import SwiftUI
import WebKit

/// A question in ink, its answer in gray and links to where the answer came from.
struct AnswerView: View {
    enum Notes {
        case canAdd(failed: Bool, add: () -> Void)
        /// `later` while there is no finished note to see it in.
        case added(later: Bool)
    }

    let question: Question
    /// Google's own HTML, when Gemini searched.
    let suggestions: String?
    /// Nil when there is nothing to add or nowhere to add it.
    let notes: Notes?
    let onShow: (_ atMs: Int, _ segmentID: Segment.ID?) -> Void
    let onOpenNotes: () -> Void
    @Environment(\.openURL) private var openURL
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            AskHeadline(question.question, detail: question.answer)
            if !words.isEmpty || notes != nil {
                WrappingRow(spacing: 4) {
                    ForEach(Array(words.enumerated()), id: \.offset) { _, word in
                        switch word {
                        case .plain(let text): Text(verbatim: text)
                        case .link(let text, let label, let after, let open):
                            HStack(spacing: 0) {
                                Button(action: open) {
                                    Text(verbatim: text).underline().foregroundStyle(.look(.ink))
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(Text(verbatim: label))
                                .accessibilityAddTraits(.isLink)
                                Text(verbatim: after)
                            }
                        }
                    }
                    addButton
                }
                .textStyle(.detail)
                .foregroundStyle(.look(.gray))
            }
            if let suggestions { SearchSuggestions(html: suggestions).frame(height: 56) }
        }
    }

    @ViewBuilder private var addButton: some View {
        switch notes {
        case .canAdd(let failed, let add):
            if failed { Text("That could not be saved.") }
            Button(action: add) { Text("Add to notes").underline().contentShape(Rectangle()) }
                .buttonStyle(.plain).layoutValue(key: RoomBefore.self, value: 10)
                .accessibilityLabel(Text(verbatim: "Add to notes. \(question.question)"))
        case .added(let later): Text(later ? "Will be in the finished note" : "In your notes").layoutValue(key: RoomBefore.self, value: 10)
        case nil: EmptyView()
        }
    }

    // MARK: Where it came from

    private enum Word {
        case plain(String)
        case link(String, label: String, after: String, open: () -> Void)
    }

    private struct Place {
        var lead: String
        var text: String
        var label: String
        var open: () -> Void
    }

    /// Such as "Heard at 18:04, answered from intercom.com". Links stay apart so the keyboard can reach each one.
    private var words: [Word] {
        let heard = question.atMs.map { "Heard at \(LookFormat.clock($0))" }
        guard !places.isEmpty else { return heard.map { [.plain($0)] } ?? [] }
        var words: [Word] = [.plain(heard.map { "\($0), answered from" } ?? "From")]
        for (index, place) in places.enumerated() {
            // "the transcript at 18:04 and 18:21" says the first part once.
            let isSame = index > 0 && places[index - 1].lead == place.lead
            if !place.lead.isEmpty, !isSame { words.append(.plain(place.lead)) }
            let isLast = index == places.count - 1
            let isNextToLast = index == places.count - 2
            words.append(.link(place.text, label: place.label, after: isLast || isNextToLast ? "" : ",", open: place.open))
            if isNextToLast { words.append(.plain("and")) }
        }
        return words
    }

    private var places: [Place] {
        question.sources.map { source in
            switch source {
            case .transcript(let id, let atMs):
                let time = LookFormat.clock(atMs)
                return Place(lead: "the transcript at", text: time, label: "Show the transcript at \(time)") { onShow(atMs, id) }
            case .screen(_, let atMs):
                let time = LookFormat.clock(atMs)
                return Place(lead: "the screen at", text: time, label: "Show the transcript at \(time)") { onShow(atMs, nil) }
            case .note:
                return Place(lead: "", text: "your notes", label: "Open your notes", open: onOpenNotes)
            case .video(let videoID, let title, let atMs):
                let time = LookFormat.clock(atMs)
                return Place(lead: "", text: "\(title) at \(time)", label: "Open \(title) on YouTube at \(time)") {
                    app.watch(Video.link(to: videoID, atMs: atMs))
                }
            case .web(let title, let url):
                let site = Self.site(title, url)
                return Place(lead: "", text: site, label: "Open \(title), \(site)") { openURL(url) }
            }
        }
    }

    private static func site(_ title: String, _ url: URL) -> String {
        let host = url.host() ?? title
        // Gemini links go through Google first, and their title is the real site.
        if host.hasSuffix("vertexaisearch.cloud.google.com") { return title }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

/// GoatolaLook's two-tone headline at answer size. That one wraps to more width than it has,
/// because its room for tall letters is also at the sides, so long lines were cut off here.
struct AskHeadline: View {
    private let fact: String
    private let detail: String?

    init(_ fact: String, detail: String? = nil) {
        self.fact = fact
        self.detail = detail
    }

    var body: some View {
        words.textRenderer(TallLetters()).textStyle(.answer).fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    /// The answer follows on the same line, so a question typed without its mark gets a full stop.
    private var ended: String { fact.last.map { ".?!:;,…".contains($0) } ?? true ? fact : fact + "." }

    private var words: Text {
        let fact = Text(verbatim: ended).foregroundStyle(.look(.ink))
        guard let detail, !detail.isEmpty else { return fact }
        return Text("\(fact) \(Text(verbatim: detail).foregroundStyle(.look(.headlineGray)))")
    }
}

/// The tight line height ends above the bottom of letters such as g, and SwiftUI cuts off what is outside.
private struct TallLetters: TextRenderer {
    var displayPadding: EdgeInsets { EdgeInsets(top: 11, leading: 0, bottom: 11, trailing: 0) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout { context.draw(line) }
    }
}

/// Extra room before a view in a `WrappingRow`, unless it starts a line.
private struct RoomBefore: LayoutValueKey {
    static let defaultValue: CGFloat = 0
}

/// Puts views in a line and starts a new line when they run out of room.
private struct WrappingRow: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let places = places(in: proposal.width ?? .infinity, subviews)
        return CGSize(width: places.map(\.maxX).max() ?? 0, height: places.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, place) in zip(subviews, places(in: bounds.width, subviews)) {
            view.place(
                at: CGPoint(x: bounds.minX + place.minX, y: bounds.minY + place.minY),
                proposal: ProposedViewSize(place.size))
        }
    }

    private func places(in width: CGFloat, _ subviews: Subviews) -> [CGRect] {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        return subviews.map { view in
            let size = view.sizeThatFits(ProposedViewSize(width: width.isFinite ? width : nil, height: nil))
            if x > 0 { x += view[RoomBefore.self] }
            if x > 0, x + size.width > width + 0.5 {
                x = 0
                y += lineHeight
                lineHeight = 0
            }
            defer {
                x += size.width + spacing
                lineHeight = max(lineHeight, size.height)
            }
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
    }
}

/// Google's terms ask for its search suggestions to be shown, unchanged, beside an answer Gemini searched for.
private struct SearchSuggestions: NSViewRepresentable {
    let html: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.underPageBackgroundColor = .clear
        view.setAccessibilityLabel("Google search suggestions")
        view.loadHTMLString(html, baseURL: nil)
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard action.navigationType != .other else { return .allow }
            if let url = action.request.url, url.scheme == "https" { NSWorkspace.shared.open(url) }
            return .cancel
        }
    }
}
