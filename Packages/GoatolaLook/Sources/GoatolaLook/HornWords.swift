import Foundation
import GoatolaKit

/// What VoiceOver says about a horn.
enum HornWords {
    static func describe(
        segments: [Segment], drafts: [HeardSegment] = [], highlighted: Set<Int64> = []
    ) -> String {
        var spokenMs: [AudioSource: Int] = [:]
        for segment in segments { spokenMs[segment.source, default: 0] += max(0, segment.endMs - segment.startMs) }
        for draft in drafts { spokenMs[draft.source, default: 0] += max(0, draft.endMs - draft.startMs) }
        let total = spokenMs.values.reduce(0, +)
        guard total > 0 else { return "Nobody has talked yet." }

        let lengthMs = max(segments.map(\.endMs).max() ?? 0, drafts.map(\.endMs).max() ?? 0)
        if let first = segments.first, Video.isVideo(meetingID: first.meetingID) {
            return "\(length(lengthMs)). This is a video." + highlight(segments, highlighted)
        }
        let mine = Int((Double(spokenMs[.mic] ?? 0) / Double(total) * 100).rounded())
        var words = "\(length(lengthMs)). You did \(mine) percent of the talking and everyone else did \(100 - mine) percent."
        words += highlight(segments, highlighted)
        if let talking = drafts.max(by: { $0.endMs < $1.endMs }) {
            words += talking.source == .mic ? " You are talking now." : " Someone else is talking now."
        }
        return words
    }

    private static func highlight(_ segments: [Segment], _ highlighted: Set<Int64>) -> String {
        segments.filter { highlighted.contains($0.id) }.map(\.startMs).min()
            .map { " Highlighted at \(LookFormat.clock($0))." } ?? ""
    }

    private static func length(_ ms: Int) -> String {
        guard ms >= 60_000 else { return "Under a minute long" }
        return LookFormat.length(minutes: ms / 60_000) + " long"
    }
}

public enum LookFormat {
    /// 18:42, or 1:05:09 after an hour.
    public static func clock(_ ms: Int) -> String {
        let seconds = max(0, ms) / 1_000
        let minutesAndSeconds = String(format: "%02d:%02d", seconds / 60 % 60, seconds % 60)
        return seconds >= 3_600 ? "\(seconds / 3_600):\(minutesAndSeconds)" : minutesAndSeconds
    }

    /// 27 minutes, or 1 hour 5 minutes.
    public static func length(minutes: Int) -> String {
        let hours = minutes / 60
        let rest = minutes % 60
        let hourWords = hours == 1 ? "1 hour" : "\(hours) hours"
        let minuteWords = rest == 1 ? "1 minute" : "\(rest) minutes"
        if hours == 0 { return minuteWords }
        return rest == 0 ? hourWords : "\(hourWords) \(minuteWords)"
    }

    /// Today, Yesterday, Dec 12 or Dec 12, 2025.
    public static func day(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
            calendar.isDate(date, inSameDayAs: yesterday)
        {
            return "Yesterday"
        }
        let format = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).month(.abbreviated).day()
        let isThisYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        return date.formatted(isThisYear ? format : format.year())
    }

    /// Ends a title or a typed line so a gray sentence can follow it. Display only.
    static func ended(_ text: String) -> String {
        guard let last = text.last(where: { !$0.isWhitespace }) else { return text }
        return ".?!:;,…".contains(last) ? text : text + "."
    }
}
