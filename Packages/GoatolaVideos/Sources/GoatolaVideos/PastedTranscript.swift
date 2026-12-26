import Foundation
import GoatolaKit

/// Reads the transcript YouTube shows under a video, copied by hand.
public enum PastedTranscript {
    /// Times can be on their own line or in front of the words. Returns nothing when there are no times or no words.
    public static func passages(in text: String) -> [CaptionLine] { Passages.join(lines(in: text)) }

    static func lines(in text: String) -> [CaptionLine] {
        let rows = text.split(whereSeparator: \.isNewline)
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }.filter { !$0.isEmpty }
        // One style is used all the way down. When times have their own lines, "2:30 is late" is something said.
        guard let first = rows.lazy.compactMap(time).first else { return [] }
        let timesStandAlone = first.words.isEmpty

        var found: [(ms: Int, words: [String])] = []
        var before: [String] = []
        for row in rows {
            if let (ms, words) = time(row), words.isEmpty || !timesStandAlone, ms >= found.last?.ms ?? 0 {
                found.append((ms, before + (words.isEmpty ? [] : [words])))
                before = []
            } else if found.isEmpty {
                before.append(row)
            } else if !(found[found.count - 1].words.isEmpty && row == spoken(found[found.count - 1].ms)) {
                found[found.count - 1].words.append(row)
            }
        }
        return found.indices.map { index in
            let (ms, words) = found[index]
            let text = words.joined(separator: " ")
            // Nothing says when the last line ends, so go by how long the words take to say.
            let guess = ms + max(2_000, text.split(separator: " ").count * 400)
            return CaptionLine(startMs: ms, endMs: index + 1 < found.count ? found[index + 1].ms : guess, text: text)
        }.filter { !$0.text.isEmpty }
    }

    /// Reads `1:15`, `1:02:05` and `[1:15]` at the start of a row.
    private static func time(_ row: String) -> (ms: Int, words: String)? {
        guard let match = row.prefixMatch(of: /[\[(]?(?:(\d{1,2}):)?(\d{1,3}):(\d{2})[\])]?(?: |$)/),
            let minutes = Int(match.output.2), let seconds = Int(match.output.3), seconds < 60
        else { return nil }
        let hours = match.output.1.flatMap { Int($0) }
        if hours != nil, minutes >= 60 { return nil }
        return (((hours ?? 0) * 3_600 + minutes * 60 + seconds) * 1_000, String(row[match.range.upperBound...]))
    }

    /// YouTube also copies each time in words for screen readers, such as `1 minute, 15 seconds`.
    private static func spoken(_ ms: Int) -> String {
        let seconds = ms / 1_000
        let parts = [(seconds / 3_600, "hour"), (seconds / 60 % 60, "minute"), (seconds % 60, "second")]
            .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)\($0.0 == 1 ? "" : "s")" }
        return parts.isEmpty ? "0 seconds" : parts.joined(separator: ", ")
    }
}
