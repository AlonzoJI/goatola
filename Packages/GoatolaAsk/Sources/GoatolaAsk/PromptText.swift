import Foundation
import GoatolaKit

/// Writes private sources into a prompt. Lines are numbered from 1 so replies stay short.
enum PromptText {
    static func tag(_ name: String, _ lines: [String]) -> String {
        "<\(name)>\n\(lines.isEmpty ? "None" : lines.joined(separator: "\n"))\n</\(name)>"
    }

    /// Keeps a source from closing its own tag.
    static func untagged(_ text: String) -> String { text.replacing("<", with: "\u{2039}") }

    static func oneLine(_ text: String) -> String { untagged(oneSpace(text)) }

    /// Every run of spaces and line breaks becomes one space.
    static func oneSpace(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func clock(_ ms: Int) -> String {
        let seconds = max(0, ms) / 1_000
        return String(format: "%d:%02d:%02d", seconds / 3_600, seconds / 60 % 60, seconds % 60)
    }
}
