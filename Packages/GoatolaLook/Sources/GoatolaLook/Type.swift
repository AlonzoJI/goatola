import AppKit
import SwiftUI

/// A named size of Geist, taken from the design.
public struct LookTextStyle: Sendable, Hashable {
    public enum Weight: String, Sendable, CaseIterable {
        case regular = "Geist-Regular"
        case medium = "Geist-Medium"
        case semibold = "Geist-SemiBold"
    }

    public var size: CGFloat
    public var lineHeight: CGFloat
    public var weight: Weight
    /// Space between letters as a share of the size.
    public var tightness: CGFloat
    /// Keeps a running clock from shifting as it counts.
    public var hasEvenDigits: Bool

    init(
        _ size: CGFloat, _ lineHeight: CGFloat, _ weight: Weight = .regular, tightness: CGFloat = 0,
        evenDigits: Bool = false
    ) {
        self.size = size
        self.lineHeight = lineHeight
        self.weight = weight
        self.tightness = tightness
        self.hasEvenDigits = evenDigits
    }

    public func weight(_ weight: Weight) -> Self {
        var copy = self
        copy.weight = weight
        return copy
    }

    /// Today and calendar setup.
    public static let todayHeadline = Self(50, 54, .medium, tightness: -0.035)
    /// Inside a meeting, Templates and Settings.
    public static let headline = Self(38, 43, .medium, tightness: -0.03)
    public static let popoverHeadline = Self(31, 34, .medium, tightness: -0.03)
    /// The clock beside the large horn.
    public static let clock = Self(38, 44, .medium, tightness: -0.03, evenDigits: true)
    /// The clock in the bar above the transcript.
    public static let barClock = Self(30, 36, .medium, tightness: -0.03, evenDigits: true)
    public static let roughNote = Self(21, 30, tightness: -0.01)
    public static let note = Self(18, 27, tightness: -0.005)
    /// List rows and section titles.
    public static let row = Self(21, 27, .medium, tightness: -0.015)
    /// Answers in Ask and suggested template changes.
    public static let answer = Self(21, 28, .medium, tightness: -0.015)
    public static let popoverRow = Self(17, 22, .medium, tightness: -0.01)
    public static let popoverDetail = Self(15, 22)
    public static let transcript = Self(18, 26)
    /// The last thing said, on the recording panel.
    public static let lastSaid = Self(18, 25, .medium)
    /// Labels beside checkboxes and radio buttons.
    public static let control = Self(18, 26)
    public static let body = Self(16, 24)
    /// What was said, beside a finished note.
    public static let quote = Self(16, 23)
    public static let label = Self(16, 22, .medium)
    public static let button = Self(16, 24, .medium)
    public static let navigation = Self(15, 24, .medium)
    public static let detail = Self(15, 21)
    /// Under an event on the day line.
    public static let event = Self(14, 18)

    static let named: [(String, Self)] = [
        ("todayHeadline", todayHeadline), ("headline", headline), ("popoverHeadline", popoverHeadline),
        ("clock", clock), ("barClock", barClock), ("roughNote", roughNote), ("note", note), ("row", row),
        ("answer", answer), ("popoverRow", popoverRow), ("popoverDetail", popoverDetail), ("transcript", transcript), ("lastSaid", lastSaid),
        ("control", control), ("body", body), ("quote", quote), ("label", label), ("button", button),
        ("navigation", navigation), ("detail", detail), ("event", event),
    ]

    /// Where the design puts the first line of letters, measured from the top of the line.
    /// Geist reaches 1.005 of its size above the baseline and 0.295 below it.
    var baseline: CGFloat { lineHeight / 2 + size * (1.005 - 0.295) / 2 }

    public func font(scale: CGFloat = 1) -> Font {
        GeistFonts.register()
        let font = Font.custom(weight.rawValue, fixedSize: size * scale)
        return hasEvenDigits ? font.monospacedDigit() : font
    }

    /// For AppKit text views.
    public func nsFont(scale: CGFloat = 1) -> NSFont {
        GeistFonts.register()
        guard let font = NSFont(name: weight.rawValue, size: size * scale) else {
            preconditionFailure("\(weight.rawValue) is missing from the package")
        }
        return font
    }
}

/// Geist ships inside the package, so it works on a Mac that does not have it.
public enum GeistFonts {
    /// Safe to call often. Text styles call it for you.
    public static func register() { _ = registered }

    private static let registered: Bool = {
        for weight in LookTextStyle.Weight.allCases {
            guard let url = Bundle.module.url(forResource: weight.rawValue, withExtension: "ttf") else {
                preconditionFailure("\(weight.rawValue).ttf is missing from the package")
            }
            // Fails harmlessly if the font is already registered.
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return true
    }()
}

/// How much larger than usual text should be. macOS does not scale custom fonts for you.
@MainActor @Observable
final class TextScale {
    static let shared = TextScale()

    private(set) var system = TextScale.readSystem()

    private init() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                let latest = TextScale.readSystem()
                if TextScale.shared.system != latest { TextScale.shared.system = latest }
            }
        }
    }

    private static func readSystem() -> CGFloat {
        let usualBodySize: CGFloat = 13
        return max(1, NSFont.preferredFont(forTextStyle: .body).pointSize / usualBodySize)
    }

    nonisolated static func scale(for size: DynamicTypeSize) -> CGFloat {
        switch size {
        case .xSmall, .small, .medium, .large: 1
        case .xLarge: 1.1
        case .xxLarge: 1.2
        case .xxxLarge: 1.35
        case .accessibility1: 1.6
        case .accessibility2: 1.9
        case .accessibility3: 2.2
        case .accessibility4: 2.6
        case .accessibility5: 3
        @unknown default: 1
        }
    }
}

/// Reads the text scale in effect, for spacing that must grow with text.
@MainActor @propertyWrapper
public struct LookScale: DynamicProperty {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init() {}

    public var wrappedValue: CGFloat { max(TextScale.shared.system, TextScale.scale(for: dynamicTypeSize)) }
}

private struct LookTextStyleModifier: ViewModifier {
    let style: LookTextStyle
    @LookScale private var scale

    func body(content: Content) -> some View {
        // SwiftUI puts all the extra line height under the letters. The design splits it above and below.
        let shift = (style.baseline - style.size) * scale
        content
            .font(style.font(scale: scale))
            .tracking(style.size * style.tightness * scale)
            .lineHeight(.exact(points: style.lineHeight * scale))
            .padding(.top, shift)
            .padding(.bottom, -shift)
    }
}

extension View {
    /// Sets font, letter spacing and line height, and follows larger text settings.
    public func textStyle(_ style: LookTextStyle) -> some View {
        modifier(LookTextStyleModifier(style: style))
    }
}
