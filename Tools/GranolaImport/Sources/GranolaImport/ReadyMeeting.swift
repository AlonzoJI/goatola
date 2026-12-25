import Foundation
import GoatolaKit

/// An exported meeting in Goatola's own types.
struct ReadyMeeting {
    /// Marks where the meeting came from, and is the same every time the file is read.
    let id: String
    let title: String
    let startedAt: Date
    let guests: [Guest]
    let raw: RawNotes
    let summary: String
    let segments: [HeardSegment]

    var endedAt: Date? {
        segments.last.map { startedAt.addingTimeInterval(Double($0.endMs) / 1_000) }
    }

    init(_ data: Data) throws(BadExport) {
        let export = try ExportedMeeting.read(data)
        guard export.id.wholeMatch(of: /[A-Za-z0-9_\-]{1,100}/) != nil else {
            throw BadExport(reason: "id can only have letters, numbers, hyphens and underscores")
        }
        guard let start = ExportTime(export.start) else {
            throw BadExport(reason: "start is not a date and time with a time zone")
        }
        id = "granola-\(export.id)"
        let title = export.title?.onOneLine ?? ""
        self.title = title.isEmpty ? "Untitled meeting" : title
        startedAt = start.date
        guests = (export.guests ?? []).compactMap { person in
            let name = person.name?.onOneLine
            let email = person.email?.onOneLine
            guard name?.isEmpty == false || email?.isEmpty == false else { return nil }
            return Guest(name: name?.isEmpty == false ? name : nil, email: email?.isEmpty == false ? email : nil)
        }
        raw = RawNotes(markdown: export.privateNotes ?? "")
        summary = export.summary ?? ""
        segments = Self.segments(export.transcript ?? [], start)
    }

    /// Times count from the first turn, because Granola gives the planned start and not when it began to listen.
    private static func segments(_ turns: [ExportedMeeting.Turn], _ start: ExportTime) -> [HeardSegment] {
        let spoken = turns.compactMap { turn in
            let (source, text) = words(turn)
            return text.isEmpty ? nil : (source: source, text: text, at: turn.at.flatMap(start.moment))
        }
        let origin = spoken.lazy.compactMap(\.at).first
        var starts: [Int] = []
        var next = 0
        for turn in spoken {
            var ms = next
            if let at = turn.at, let origin {
                ms = Int((at.timeIntervalSince(origin) * 1_000).rounded())
                // A time of day alone starts over at midnight.
                if ms < -43_200_000 { ms += 86_400_000 }
            }
            // The order in the file is the order things were said.
            ms = max(ms, starts.last ?? 0)
            starts.append(ms)
            next = ms + length(turn.text)
        }
        return spoken.indices.map { index in
            let turn = spoken[index]
            let gap = index + 1 < starts.count ? starts[index + 1] - starts[index] : 0
            let length = length(turn.text)
            return HeardSegment(
                source: turn.source, startMs: starts[index], endMs: starts[index] + (gap > 0 ? min(gap, length) : length),
                text: turn.text, isFinal: true)
        }
    }

    /// Goatola knows only me and them. Any other label goes in front of the words so it is not lost.
    private static func words(_ turn: ExportedMeeting.Turn) -> (AudioSource, String) {
        let text = turn.text.onOneLine
        let label = turn.speaker?.onOneLine ?? ""
        switch label.lowercased() {
        case "me", "microphone": return (.mic, text)
        case "them", "system audio", "": return (.system, text)
        default: return (.system, text.isEmpty ? "" : "\(label): \(text)")
        }
    }

    /// About how long the words take to say, at 150 words a minute.
    private static func length(_ text: String) -> Int {
        max(1, text.split(whereSeparator: \.isWhitespace).count) * 400
    }
}
