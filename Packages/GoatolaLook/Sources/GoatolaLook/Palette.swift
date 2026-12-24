import SwiftUI

/// Every color in the app. Each one is a named asset with a light and a dark value.
public enum Palette: String, CaseIterable, Sendable {
    /// Every window.
    case ground = "Ground"
    /// Jared's words, main buttons and his rings.
    case ink = "Ink"
    /// The model's words and dates.
    case gray = "Gray"
    /// The second half of large headlines.
    case headlineGray = "HeadlineGray"
    /// Recording and the next meeting.
    case marigold = "Marigold"
    /// The other person's rings on a plain window.
    case marigoldRing = "MarigoldRing"
    /// Behind the line whose source is showing.
    case highlight = "Highlight"
    /// Text on top of `highlight`.
    case highlightText = "HighlightText"
    case quietButton = "QuietButton"
    /// Rings that are not lit, and the pale shapes in a missing screen picture.
    case faint = "Faint"
    /// The line under the day and events that were not recorded.
    case dayLine = "DayLine"

    /// The recording panel. Marigold in light mode, near black in dark mode.
    case recordingPanel = "RecordingPanel"
    /// The other person's rings on `recordingPanel`.
    case recordingRing = "RecordingRing"
    case recordingButton = "RecordingButton"
    case recordingButtonText = "RecordingButtonText"

    /// Text and main buttons on marigold, which looks the same in both modes.
    case onMarigold = "OnMarigold"
    case onMarigoldButtonText = "OnMarigoldButtonText"
    case onMarigoldQuietButton = "OnMarigoldQuietButton"

    /// The outline of an empty checkbox or radio button.
    case controlBorder = "ControlBorder"
    case controlFill = "ControlFill"

    public var color: Color { Color(rawValue, bundle: .module) }
    public var nsColor: NSColor {
        guard let color = NSColor(named: rawValue, bundle: .module) else {
            preconditionFailure("\(rawValue) is missing from Colors.xcassets")
        }
        return color
    }
}

extension ShapeStyle where Self == Color {
    /// Use as `.foregroundStyle(.look(.gray))`.
    public static func look(_ color: Palette) -> Color { color.color }
}
