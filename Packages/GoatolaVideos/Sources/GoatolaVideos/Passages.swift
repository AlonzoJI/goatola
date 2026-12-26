import GoatolaKit

/// Joins short caption lines into passages that are long enough to read and to cite.
public enum Passages {
    private static let shortestMs = 15_000
    private static let longestMs = 25_000
    /// A sentence that ends this early is still a better place to stop than the middle of the next one.
    private static let earliestMs = 8_000

    /// Lines are kept whole and in order, so every word is there once.
    public static func join(_ lines: [CaptionLine]) -> [CaptionLine] {
        let lines = tidied(lines)
        var passages: [CaptionLine] = []
        var start = 0
        while start < lines.count {
            let end = lastLine(from: start, in: lines)
            passages.append(
                CaptionLine(
                    startMs: lines[start].startMs, endMs: lines[end].endMs,
                    text: lines[start...end].map(\.text).joined(separator: " ")))
            start = end + 1
        }
        return passages
    }

    private static func lastLine(from start: Int, in lines: [CaptionLine]) -> Int {
        var end = start
        var lastSentence: Int?
        while true {
            let length = lines[end].endMs - lines[start].startMs
            if endsSentence(lines[end].text) {
                if length >= shortestMs { return end }
                if length >= earliestMs { lastSentence = end }
            }
            guard end + 1 < lines.count, lines[end + 1].endMs - lines[start].startMs <= longestMs else {
                return end + 1 < lines.count ? lastSentence ?? end : end
            }
            end += 1
        }
    }

    /// Automatic captions stay up while the next line shows, so each line ends when the next one starts.
    private static func tidied(_ lines: [CaptionLine]) -> [CaptionLine] {
        var lines = lines.enumerated().filter { !$0.element.text.isEmpty }
            .sorted { ($0.element.startMs, $0.offset) < ($1.element.startMs, $1.offset) }.map(\.element)
        for index in lines.indices {
            let next = index + 1 < lines.count ? lines[index + 1].startMs : .max
            lines[index].endMs = max(lines[index].startMs + 1, min(lines[index].endMs, next))
        }
        return lines
    }

    private static func endsSentence(_ text: String) -> Bool {
        let closing = "\"'\u{201D}\u{2019})]"
        return text.last { !closing.contains($0) }.map { ".?!\u{2026}\u{3002}\u{FF1F}\u{FF01}".contains($0) } ?? false
    }
}
