import Foundation
import GoatolaKit
import NaturalLanguage

/// The only thing a web search can be made from. It holds a question and nothing about the meeting,
/// and it can't be made from a question that names someone, unless a video's title or channel already does.
struct WebQuestion: Sendable, Hashable {
    enum Refusal: Error, Hashable {
        case namesSomeone
        /// Long enough to be a pasted piece of the transcript.
        case tooLong
    }

    static let longest = 300

    let text: String

    /// - Parameters:
    ///   - names: People who must never be searched for, such as the guests. Only compared, never kept.
    ///   - publicNames: Titles and channels of videos. A name in one can be searched, unless it is also in `names`.
    init(_ question: String, names: [String], publicNames: [String] = []) throws(Refusal) {
        let text = question.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard text.count <= Self.longest else { throw .tooLong }
        guard !Self.namesSomeone(text, names, publicNames) else { throw .namesSomeone }
        self.text = text
    }

    /// Too strict on purpose. A guest called Will stops "What will it cost?", which only costs a rewording.
    private static func namesSomeone(_ text: String, _ names: [String], _ publicNames: [String]) -> Bool {
        if text.contains("@") { return true }
        let parts = Set(names.flatMap(words).filter { $0.count > 1 })
        if !parts.isDisjoint(with: words(in: text)) { return true }
        // Chinese, Japanese and Thai have no spaces, so a name there is part of a longer word.
        if parts.contains(where: { part in !part.allSatisfy(hasSpacesBetweenWords) && text.contains(part) }) { return true }

        // Catches people who were talked about but not invited. Names typed in lower case are only seen with capitals.
        let capitalized = text.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
        let known = Set(publicNames.flatMap(words))
        return [text, capitalized].contains { version in
            Self.names(in: version, [.personalName]).contains { !known.isSuperset(of: words(in: $0)) }
        }
    }

    private static func hasSpacesBetweenWords(_ letter: Character) -> Bool {
        letter.unicodeScalars.allSatisfy { $0.value < 0x0E00 || (0x1E00...0x1FFF).contains($0.value) }
    }

    static func names(in text: String, _ kinds: Set<NLTag>) -> [String] {
        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = text
        var found: [String] = []
        tagger.enumerateTags(
            in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType,
            options: [.omitWhitespace, .omitPunctuation, .joinNames]
        ) { tag, range in
            if let tag, kinds.contains(tag) { found.append(String(text[range])) }
            return true
        }
        return found
    }

    private static func words(in text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            // So that "Sam's" is still Sam.
            .replacing("\u{2019}", with: "'")
            .replacing("'s", with: " ")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}

extension [Guest] {
    /// Every name and the part of each address before the @.
    var searchableNames: [String] {
        flatMap { [$0.name, $0.email?.split(separator: "@").first.map(String.init)].compactMap(\.self) }
    }
}
