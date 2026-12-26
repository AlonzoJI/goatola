import Foundation
import GoatolaKit

/// Why a reply was rejected. The reason never holds note or transcript text.
struct ReplyProblem: Error {
    let reason: String
    init(_ reason: String) { self.reason = reason }
}

/// What every model is asked to return.
struct NoteReply: Decodable {
    struct Block: Decodable {
        enum Kind: String, Decodable {
            case heading, line
            case nextStep = "next_step"
        }

        var author: NoteAuthor
        var kind: Kind
        var text: String
        var line: Int?
        var extends: Int?
        var segments: [Int]?
        var screens: [Int]?
        var owner: String?
    }

    var summary: String
    var blocks: [Block]

    /// Some local models wrap the JSON in a code fence or other words.
    init(text: String) throws {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end,
            let reply = try? JSONDecoder().decode(NoteReply.self, from: Data(text[start...end].utf8))
        else { throw ReplyProblem("The reply was not JSON in the requested shape.") }
        self = reply
    }

    /// Computed because `Any` is not Sendable. Only uses keywords all providers accept.
    static var schema: [String: Any] {
        func nullable(_ type: String) -> [String: Any] { ["type": [type, "null"]] }
        let numbers: [String: Any] = ["type": "array", "items": ["type": "integer"]]
        return object([
            "summary": ["type": "string"],
            "blocks": [
                "type": "array",
                "items": object([
                    "author": ["type": "string", "enum": ["user", "ai"]],
                    "kind": ["type": "string", "enum": ["heading", "line", "next_step"]],
                    "text": ["type": "string"],
                    "line": nullable("integer"),
                    "extends": nullable("integer"),
                    "segments": numbers,
                    "screens": numbers,
                    "owner": nullable("string"),
                ]),
            ],
        ])
    }

    private static func object(_ properties: [String: Any]) -> [String: Any] {
        [
            "type": "object", "properties": properties, "required": properties.keys.sorted(),
            "additionalProperties": false,
        ]
    }

    // MARK: The check

    /// A line that cites half the meeting shows nobody where it came from.
    private static let mostSources = 12

    /// Headings have no source to click, so they can only name a topic.
    private static let longestHeading = 6

    /// Turns the reply into a note, or throws if it broke a rule.
    /// - Parameter dropsUnsupported: Leaves out added words the sources don't support instead of throwing.
    func document(for request: NoteRequest, dropsUnsupported: Bool = false) throws -> NoteDocument {
        let claims = ClaimCheck(mentioned: request.everythingMentioned, background: request.background)
        let typed = request.raw.wordedLines
        try checkTypedLines(typed)

        var result: [NoteBlock] = []
        var lastTyped: Int?
        var reachedNextSteps = false
        for block in blocks {
            let text = block.text.onOneLine.trimmingCharacters(in: .whitespaces)
            if block.author == .ai, text.isEmpty { continue }
            if block.kind == .nextStep, block.author == .ai {
                reachedNextSteps = true
            } else if reachedNextSteps {
                throw ReplyProblem("Something came after the next steps. They must be last.")
            }
            switch block.author {
            case .user:
                guard let number = block.line else { continue }  // checkTypedLines has already refused this.
                let line = typed[number - 1]
                lastTyped = number
                result.append(
                    NoteBlock(
                        id: Self.blockID(for: line), author: .user, kind: block.kind == .heading ? .heading : .line,
                        text: line.text, indent: line.indent, rawLineID: line.id))
            case .ai:
                if let problem = unsupported(block, text: text, lastTyped: lastTyped, typed: typed, request: request, claims) {
                    if dropsUnsupported { continue }
                    throw problem
                }
                result.append(
                    try added(
                        block, text: text, id: "ai-\(result.count + 1)", typed: typed, lastTyped: lastTyped,
                        request: request))
            }
        }
        if dropsUnsupported { result = Self.withoutEmptyHeadings(result) }
        guard !result.isEmpty || !request.hasEnoughToWriteFrom else {
            throw ReplyProblem("The note was empty, but the \(request.subject) was not.")
        }
        var summary = summary.onOneLine.trimmingCharacters(in: .whitespaces)
        if !claims.isSupported(summary, by: request.evidence) {
            guard dropsUnsupported else {
                throw ReplyProblem("The summary has a number or a name that is not in the \(request.subject).")
            }
            summary = ""
        }
        return NoteDocument(summary: summary, blocks: result)
    }

    /// Leaving out a line can leave its heading with nothing under it. Typed headings always stay.
    private static func withoutEmptyHeadings(_ blocks: [NoteBlock]) -> [NoteBlock] {
        blocks.enumerated().filter { index, block in
            guard block.author == .ai, block.kind == .heading else { return true }
            return index + 1 < blocks.count && blocks[index + 1].kind != .heading
        }.map(\.element)
    }

    private func unsupported(
        _ block: Block, text: String, lastTyped: Int?, typed: [RawLine], request: NoteRequest, _ claims: ClaimCheck
    ) -> ReplyProblem? {
        guard block.kind != .heading else {
            if request.template.sections.contains(where: { $0.title.lowercased() == text.lowercased() }) { return nil }
            return text.split(separator: " ").count <= Self.longestHeading && claims.isSupported(text, by: request.evidence)
                ? nil : ReplyProblem("An added heading says too much. Use a few words that name a topic.")
        }
        guard block.segments?.count ?? 0 <= Self.mostSources else {
            return ReplyProblem("An added line cites too many transcript lines. List only the ones that support it.")
        }
        var sources = (block.screens ?? []).filter { request.screens.indices.contains($0 - 1) }
            .compactMap { request.screens[$0 - 1].text }
        for number in block.segments ?? [] {
            // A sentence is often split over two transcript lines.
            for index in (number - 2)...number where request.segments.indices.contains(index) {
                sources += [request.segments[index].text, request.segments[index].bestText]
            }
        }
        if let line = block.extends ?? lastTyped, typed.indices.contains(line - 1) { sources.append(typed[line - 1].text) }
        return claims.isSupported(text, by: sources)
            ? nil
            : ReplyProblem(
                "An added line has a number or a name that is not in the lines it cites. Cite the lines that say it, or leave it out.")
    }

    private func checkTypedLines(_ typed: [RawLine]) throws {
        let returned = blocks.filter { $0.author == .user }
        let numbers = returned.compactMap(\.line)
        guard numbers.count == returned.count, numbers.allSatisfy({ $0 >= 1 && $0 <= typed.count })
        else { throw ReplyProblem("A user block does not match any typed line.") }
        guard Set(numbers).count == typed.count else { throw ReplyProblem("A typed line is missing.") }
        guard numbers.count == typed.count else { throw ReplyProblem("A typed line appears twice.") }
        guard numbers == numbers.sorted() else { throw ReplyProblem("A typed line was moved.") }
        for (block, line) in zip(returned, typed)
        where block.text.wordsAsSent != line.text.wordsAsSent {
            throw ReplyProblem("A typed line was changed.")
        }
    }

    private func added(
        _ block: Block, text: String, id: String, typed: [RawLine], lastTyped: Int?, request: NoteRequest
    ) throws -> NoteBlock {
        let segmentNumbers = block.segments ?? []
        let screenNumbers = block.screens ?? []
        guard segmentNumbers.allSatisfy({ $0 >= 1 && $0 <= request.segments.count }) else {
            throw ReplyProblem("An added line cites a transcript line that does not exist.")
        }
        guard screenNumbers.allSatisfy({ $0 >= 1 && $0 <= request.screens.count }) else {
            throw ReplyProblem("An added line cites a screen that does not exist.")
        }
        guard block.kind == .heading || !segmentNumbers.isEmpty || !screenNumbers.isEmpty else {
            throw ReplyProblem("An added line has no source.")
        }
        if let extends = block.extends, extends < 1 || extends > typed.count {
            throw ReplyProblem("An added line extends a typed line that does not exist.")
        }
        // A line that is not next to the one it extends stands alone, so the reading order stays as written.
        let parent = block.kind == .line && block.extends == lastTyped ? block.extends.map { typed[$0 - 1] } : nil
        let cited = segmentNumbers.map { request.segments[$0 - 1] }
        return NoteBlock(
            id: id, author: .ai, kind: block.kind.noteKind, text: text, indent: parent?.indent ?? 0,
            extendsBlockID: parent.map(Self.blockID), segmentIDs: cited.map(\.id),
            screenIDs: screenNumbers.map { request.screens[$0 - 1].id },
            // Nobody in a video can take something on for Jared.
            owner: block.kind == .nextStep && request.video == nil
                ? Self.supportedOwner(block.owner, cited: cited, guests: request.guests) : nil)
    }

    private static func blockID(for line: RawLine) -> String { "user-\(line.id)" }

    /// Words that start a name but are said all the time, such as "I will" and "may".
    private static let everydayWords: Set<String> = [
        "will", "may", "mark", "grace", "art", "rich", "frank", "bill", "drew", "chase", "pat", "sue", "rob", "hope", "joy",
        "someone", "somebody", "everyone", "everybody", "they", "them", "we", "us", "you", "he", "she", "it", "team",
    ]

    /// Drops an owner nobody named: the whole name must be said in a cited line, or belong to a guest who was named or
    /// was the only one who could be speaking.
    private static func supportedOwner(_ owner: String?, cited: [Segment], guests: [Guest]) -> String? {
        guard let owner = owner?.onOneLine.trimmingCharacters(in: .whitespaces), !owner.isEmpty else { return nil }
        if owner.lowercased() == "me" { return cited.contains { $0.source == .mic } ? "Me" : nil }
        let name = nameWords(owner).filter { $0 != "the" }
        guard !name.isEmpty else { return nil }
        let said = Set(cited.flatMap { nameWords($0.bestText) })
        let isGuest = { (guest: Guest) in Set(name).isSubset(of: nameWords(guest.name ?? "")) }
        if let guest = guests.first(where: isGuest) {
            if !said.isDisjoint(with: Set(nameWords(guest.name ?? "")).subtracting(everydayWords)) { return owner }
            return guests.count == 1 && cited.contains { $0.source == .system } ? owner : nil
        }
        return said.isSuperset(of: name) && !everydayWords.isSuperset(of: name) ? owner : nil
    }

    private static func nameWords(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}

extension NoteRequest {
    /// A few words, such as a greeting before a call drops, can honestly give an empty note.
    private static let fewestWords = 40

    /// For words a person can read when a note is refused.
    var subject: String { video == nil ? "meeting" : "video" }

    /// Everything that shows what happened, and so the only place a number can come from.
    /// Files are left out, because one can be the copy of a video. Attached videos are never evidence.
    var evidence: [String] {
        segments.flatMap { [$0.text, $0.bestText] } + screens.compactMap(\.text) + raw.lines.map(\.text)
            + guests.flatMap { [$0.name, $0.email].compactMap(\.self) } + [title, video?.channel].compactMap(\.self)
            + template.sections.map(\.title)
    }

    /// Anywhere a name could come from. Files count, because they explain how names are spelled.
    /// The copy of a video does not.
    var everythingMentioned: [String] { evidence + files.filter { !$0.isVideo }.flatMap { [$0.name, $0.text] } }

    /// What the attached videos say, and the template's copies of videos.
    var background: [String] {
        contextVideos.flatMap(\.words) + files.filter(\.isVideo).flatMap { [$0.name, $0.text] }
    }

    var hasEnoughToWriteFrom: Bool {
        let heard = segments.map(\.bestText) + screens.compactMap(\.text)
        return heard.reduce(0) { $0 + $1.split(whereSeparator: \.isWhitespace).count } >= Self.fewestWords
    }
}

extension NoteReply.Block.Kind {
    var noteKind: NoteBlockKind {
        switch self {
        case .heading: .heading
        case .line: .line
        case .nextStep: .nextStep
        }
    }
}
