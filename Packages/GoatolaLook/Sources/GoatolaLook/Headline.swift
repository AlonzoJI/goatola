import SwiftUI

/// The fact in ink, then the detail in gray.
public struct TwoToneHeadline: View {
    private let fact: String
    private let detail: String?
    private let style: LookTextStyle
    private let isBalanced: Bool

    /// - Parameter isBalanced: Evens out line lengths, as Today, calendar setup and Settings do.
    public init(_ fact: String, detail: String? = nil, style: LookTextStyle = .headline, isBalanced: Bool = false) {
        self.fact = fact
        self.detail = detail
        self.style = style
        self.isBalanced = isBalanced
    }

    public var body: some View {
        BalancedLines(isOn: isBalanced) {
            TwoTone.text(fact, detail)
                .textRenderer(WholeLetters(room: style.size / 2))
                .textStyle(style)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityAddTraits(.isHeader)
    }
}

/// The tight line height ends above the bottom of letters such as g, and SwiftUI cuts off what is outside.
private struct WholeLetters: TextRenderer {
    let room: CGFloat

    var displayPadding: EdgeInsets { EdgeInsets(top: room, leading: room, bottom: room, trailing: room) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout { context.draw(line) }
    }
}

enum TwoTone {
    static func text(_ fact: String, _ detail: String?, isFactGray: Bool = false) -> Text {
        let factText = Text(verbatim: LookFormat.ended(fact)).foregroundStyle(.look(isFactGray ? .gray : .ink))
        guard let detail, !detail.isEmpty else { return factText }
        return Text("\(factText) \(Text(verbatim: detail).foregroundStyle(.look(.headlineGray)))")
    }
}

/// Finds the narrowest width that keeps the same number of lines.
struct BalancedLines: Layout {
    var isOn: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let text = subviews.first else { return .zero }
        return text.sizeThatFits(ProposedViewSize(width: width(for: proposal.width, text), height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let text = subviews.first else { return }
        text.place(
            at: bounds.origin,
            proposal: ProposedViewSize(width: width(for: proposal.width ?? bounds.width, text), height: nil))
    }

    private func width(for proposed: CGFloat?, _ text: LayoutSubview) -> CGFloat? {
        guard isOn, let proposed, proposed.isFinite, proposed > 0 else { return proposed }
        func height(_ width: CGFloat) -> CGFloat {
            text.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        }
        let target = height(proposed)
        var tooNarrow: CGFloat = 0
        var fits = proposed
        while fits - tooNarrow > 1 {
            let middle = (tooNarrow + fits) / 2
            if height(middle) <= target { fits = middle } else { tooNarrow = middle }
        }
        return fits.rounded(.up)
    }
}
