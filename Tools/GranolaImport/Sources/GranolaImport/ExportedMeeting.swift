import Foundation
import GoatolaKit

/// One file in the export folder. The README describes the format.
struct ExportedMeeting: Decodable {
    struct Person: Decodable {
        var name: String?
        var email: String?
    }

    struct Turn: Decodable {
        /// A time of day in the time zone of `start`, or a full timestamp.
        var at: String?
        var speaker: String?
        var text: String
    }

    var id: String
    var title: String?
    var start: String
    var guests: [Person]?
    var privateNotes: String?
    var summary: String?
    var transcript: [Turn]?
}

/// Why a file was left out. Says nothing about what the meeting says.
struct BadExport: Error, Equatable {
    var reason: String
}

extension ExportedMeeting {
    static func read(_ data: Data) throws(BadExport) -> ExportedMeeting {
        do {
            return try JSONDecoder().decode(ExportedMeeting.self, from: data)
        } catch DecodingError.keyNotFound(let key, let context) {
            throw BadExport(reason: "\(name(context.codingPath + [key])) is missing")
        } catch DecodingError.typeMismatch(_, let context), DecodingError.valueNotFound(_, let context) {
            guard !context.codingPath.isEmpty else { throw BadExport(reason: "it does not hold one meeting") }
            throw BadExport(reason: "\(name(context.codingPath)) is not in the expected form")
        } catch {
            throw BadExport(reason: "it is not complete JSON")
        }
    }

    /// Only keys this format defines, such as `transcript 12 text`.
    private static func name(_ path: [any CodingKey]) -> String {
        path.map { key in key.intValue.map { String($0 + 1) } ?? key.stringValue }.joined(separator: " ")
    }
}

/// A moment written as ISO 8601, with the day and time zone kept so that a time of day can be placed.
struct ExportTime {
    let date: Date
    private let day: String
    private let zone: String

    init?(_ text: String) {
        let pattern = /(\d{4}-\d{2}-\d{2})T(\d{2}:\d{2})(:\d{2})?(?:\.\d+)?(Z|[+-]\d{2}:\d{2})/
        guard let match = text.trimmingCharacters(in: .whitespacesAndNewlines).wholeMatch(of: pattern),
            let date = Self.date(match.1, "\(match.2)\(match.3 ?? ":00")", match.4)
        else { return nil }
        self.date = date
        day = String(match.1)
        zone = String(match.4)
    }

    /// The moment a turn began. Nil when the time can't be read.
    func moment(_ text: String) -> Date? {
        guard text.wholeMatch(of: /\d{2}:\d{2}:\d{2}/) != nil else { return ExportTime(text)?.date }
        return Self.date(day, text, zone)
    }

    private static func date(_ day: some StringProtocol, _ time: some StringProtocol, _ zone: some StringProtocol) -> Date? {
        try? Date("\(day)T\(time)\(zone)", strategy: .iso8601)
    }
}

extension String {
    /// Without control characters, which can cut text short in SQLite and confuse search. Line breaks and tabs stay.
    var withoutControls: String {
        var kept = String.UnicodeScalarView()
        kept.append(
            contentsOf: unicodeScalars.filter {
                $0.properties.generalCategory != .control || $0 == "\n" || $0 == "\r" || $0 == "\t"
            })
        return String(kept)
    }

    var onOneLine: String {
        withoutControls.split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
    }
}
