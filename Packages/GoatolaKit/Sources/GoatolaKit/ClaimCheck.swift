import Foundation
import NaturalLanguage

/// Finds numbers and names in a model's words that its sources never mention.
///
/// It compares words, so it can't tell when a sentence says the opposite of its source.
public struct ClaimCheck: Sendable {
    private let names: Set<String>
    private let background: Background?
    /// False outside English, where numbers and capital letters work differently. Nothing is checked then.
    private let isEnglish: Bool

    /// - Parameter mentioned: Everything a name may come from: the transcript, screens, typed lines, title, guests and files.
    /// - Parameter background: Words that are no evidence, such as an attached video's. What only they say is found in
    ///   every language, and so are terms in capitals such as HEART.
    public init(mentioned: [String], background: [String] = []) {
        let words = mentioned.flatMap(Self.words)
        names = Set(words)
        self.background = background.isEmpty ? nil : Background(background, mentioned: mentioned, words: words)
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(mentioned.joined(separator: "\n").prefix(5_000)))
        isEnglish = recognizer.languageHypotheses(withMaximum: 1).allSatisfy { $0.key == .english || $0.value < 0.8 }
    }

    /// - Parameter sources: The words the claim cites. Its numbers must be in them.
    public func isSupported(_ claim: String, by sources: [String]) -> Bool {
        if let background, saysOnlyWhatIsIn(background, claim) { return false }
        guard isEnglish else { return true }
        return Self.claimedNumbers(in: claim).isSubset(of: Self.numbers(in: sources.joined(separator: " ")))
            && namesOnlyPeopleMentioned(claim)
    }

    // MARK: Background

    private struct Background: Sendable {
        /// Words and numbers that nobody mentioned outside the background.
        var words: Set<String>
        var numbers: Set<Double>
        /// The first letters of everything mentioned, to tell that PM stands for "product manager".
        var initials: String

        init(_ background: [String], mentioned: [String], words said: [String]) {
            words = Set(background.flatMap(ClaimCheck.words)).subtracting(said)
            numbers = ClaimCheck.numbers(in: background.joined(separator: "\n"))
                .subtracting(ClaimCheck.numbers(in: mentioned.joined(separator: "\n")))
            initials = String(said.compactMap(\.first))
        }
    }

    private func saysOnlyWhatIsIn(_ background: Background, _ claim: String) -> Bool {
        if !Self.claimedNumbers(in: claim).isDisjoint(with: background.numbers) { return true }
        if Self.peopleStartingSentences(in: claim).flatMap(Self.words).contains(where: background.words.contains) { return true }
        var startsSentence = true
        for piece in claim.split(whereSeparator: \.isWhitespace) {
            let isFirst = startsSentence
            startsSentence = piece.last.map { ".?!:".contains($0) } ?? false
            for word in piece.split(whereSeparator: { !$0.isLetter && !"'\u{2019}".contains($0) }) {
                guard word.first?.isUppercase == true, word.count > 1 else { continue }
                let isTerm = word.filter(\.isLetter).dropLast(word.last == "s" ? 1 : 0).allSatisfy(\.isUppercase)
                guard isTerm || !isFirst, !Self.words(String(word)).allSatisfy(isMentioned) else { continue }
                if isTerm, background.initials.contains(word.filter(\.isUppercase).lowercased()) { continue }
                if Self.words(String(word)).contains(where: background.words.contains) { return true }
            }
        }
        return false
    }

    // MARK: Names

    /// Capitalized words inside a sentence are names, because notes are written in sentence case.
    /// Every sentence starts with a capital, so its first word only counts when macOS takes it for a person's name.
    private func namesOnlyPeopleMentioned(_ claim: String) -> Bool {
        guard Self.peopleStartingSentences(in: claim).allSatisfy({ Self.words($0).allSatisfy(isMentioned) })
        else { return false }
        var startsSentence = true
        for piece in claim.split(whereSeparator: \.isWhitespace) {
            let endsSentence = piece.last.map { ".?!:".contains($0) } ?? false
            defer { startsSentence = endsSentence }
            guard !startsSentence else { continue }
            for word in piece.split(whereSeparator: { !$0.isLetter && !"'\u{2019}".contains($0) }) {
                guard let first = word.first, first.isUppercase, word.count > 1, !Self.isShorthand(word) else { continue }
                guard Self.words(String(word)).allSatisfy(isMentioned) else { return false }
            }
        }
        return true
    }

    private static func peopleStartingSentences(in claim: String) -> [String] {
        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = claim
        tagger.setLanguage(.english, range: claim.startIndex..<claim.endIndex)
        var people: [String] = []
        claim.enumerateSubstrings(in: claim.startIndex..., options: .bySentences) { _, sentence, _, _ in
            guard let start = claim[sentence].firstIndex(where: \.isLetter) else { return }
            let (tag, word) = tagger.tag(at: start, unit: .word, scheme: .nameType)
            if tag == .personalName, claim[start].isUppercase, !isShorthand(claim[word]) { people.append(String(claim[word])) }
        }
        return people
    }

    private func isMentioned(_ word: String) -> Bool {
        names.contains(word) || (word.hasSuffix("s") && names.contains(String(word.dropLast())))
    }

    /// Such as PM or API, which can stand for words that were said in full. Also I'm, Me and Them.
    private static func isShorthand(_ word: Substring) -> Bool {
        let bare = word.filter(\.isLetter)
        return (bare.count <= 5 && bare.dropLast(bare.last == "s" ? 1 : 0).allSatisfy(\.isUppercase))
            || word.hasPrefix("I'") || word.hasPrefix("I\u{2019}") || word == "Me" || word == "Them"
    }

    private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
            .replacing("\u{2019}", with: "'").replacing("'s", with: " ").replacing("'", with: "")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    // MARK: Numbers

    /// Ten and below in words are left out, because "the other two" counts things without quoting anyone.
    private static func claimedNumbers(in text: String) -> Set<Double> {
        var found: Set<Double> = []
        var spelled: [Double] = []
        func endSpelled() {
            if let value = value(of: spelled[...]), value > 10 { found.insert(value) }
            spelled = []
        }
        for token in tokens(text) {
            if let digits = digits(token) {
                endSpelled()
                found.insert(digits.whole)
            } else if let value = spelledValues[token] {
                spelled.append(value)
            } else if token != "and" || spelled.isEmpty {
                endSpelled()
            }
        }
        endSpelled()
        return found
    }

    /// Every number the text could mean, so "two hundred thousand" also gives 200.
    private static func numbers(in text: String) -> Set<Double> {
        var found: Set<Double> = []
        var spelled: [Double] = []
        func endSpelled() {
            for start in spelled.indices {
                for end in start..<min(spelled.count, start + 8) {
                    let part = spelled[start...end]
                    if let value = value(of: part) { found.insert(value) }
                }
            }
            spelled = []
        }
        for token in tokens(text) {
            if let digits = digits(token) {
                found.formUnion([digits.plain, digits.whole])
                spelled.append(digits.whole)
            } else if let value = spelledValues[token] ?? looseValues[token] {
                spelled.append(value)
            } else if token != "and" && token != "a" {
                endSpelled()
            }
        }
        endSpelled()
        return found
    }

    /// Reads words such as [2, 100, 5] as 205, [15, 100] as 1500 and [20, 20, 6] as 2026.
    private static func value(of parts: ArraySlice<Double>) -> Double? {
        guard let first = parts.first else { return nil }
        var total = 0.0
        var current = first
        for part in parts.dropFirst() {
            if part == 100 {
                current *= 100
            } else if part >= 1_000 {
                total += current * part
                current = 0
            } else if isRoom(for: part, after: current) {
                current += part
            } else {
                // Years and prices are said in pairs.
                current = current * 100 + part
            }
        }
        return total + current
    }

    /// True for 20 and 6, or 200 and 45, but not for 20 and 26.
    private static func isRoom(for part: Double, after current: Double) -> Bool {
        let tens = current.truncatingRemainder(dividingBy: 100)
        return tens == 0 || (tens >= 20 && tens.truncatingRemainder(dividingBy: 10) == 0 && part < 10)
    }

    private static func tokens(_ text: String) -> [String] {
        text.lowercased().matches(of: /\d[\d,]*(?:\.\d+)?[a-z]*|[a-z]+/).map { String($0.output) }
    }

    /// `whole` counts the k in "200k". `plain` does not.
    private static func digits(_ token: String) -> (plain: Double, whole: Double)? {
        guard token.first?.isNumber == true else { return nil }
        let number = token.prefix { $0.isNumber || $0 == "," || $0 == "." }
        guard let plain = Double(number.replacing(",", with: "")) else { return nil }
        let scale: Double =
            switch token.dropFirst(number.count) {
            case "k": 1_000
            case "m", "mm": 1_000_000
            case "b", "bn": 1_000_000_000
            default: 1
            }
        return (plain, plain * scale)
    }

    private static let looseValues: [String: Double] = [
        "first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "sixth": 6, "seventh": 7, "eighth": 8, "ninth": 9,
        "tenth": 10, "once": 1, "twice": 2, "half": 50, "quarter": 25, "couple": 2, "grand": 1_000,
    ]

    private static let spelledValues: [String: Double] = {
        var values: [String: Double] = [
            "dozen": 12, "hundred": 100, "thousand": 1_000, "million": 1_000_000, "billion": 1_000_000_000,
            "eleventh": 11, "twelfth": 12, "twentieth": 20, "thirtieth": 30,
        ]
        let small = [
            "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
            "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
        ]
        for (value, word) in small.enumerated() {
            values[word] = Double(value)
            if value > 12 { values[word + "th"] = Double(value) }
        }
        for (index, word) in ["twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"].enumerated() {
            values[word] = Double((index + 2) * 10)
        }
        return values
    }()
}
