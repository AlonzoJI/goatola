import Foundation

enum CaptionText {
    /// The only changes ever made to the words. YouTube encodes captions twice, so they are decoded twice.
    /// Every run of spaces and line breaks then becomes one space.
    static func clean(_ raw: String) -> String {
        decoded(decoded(raw)).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Decodes one layer and leaves anything it does not know as it is.
    static func decoded(_ text: String) -> String {
        text.replacing(/&(?:#(\d{1,7})|#[xX]([0-9A-Fa-f]{1,6})|([A-Za-z]+));/) { match in
            if let decimal = match.output.1 { return character(UInt32(decimal)) ?? String(match.output.0) }
            if let hex = match.output.2 { return character(UInt32(hex, radix: 16)) ?? String(match.output.0) }
            return match.output.3.flatMap { named[$0.lowercased()] } ?? String(match.output.0)
        }
    }

    private static let named = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{a0}"]

    private static func character(_ number: UInt32?) -> String? {
        guard let number, number > 0, let scalar = Unicode.Scalar(number) else { return nil }
        return String(Character(scalar))
    }
}
