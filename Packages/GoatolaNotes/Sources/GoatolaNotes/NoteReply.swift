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

    /// Turns the reply into a note, or throws if it broke a rule.
    func document(for request: NoteRequest) throws -> NoteDocument {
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
                result.append(
                    try added(
                        block, text: text, id: "ai-\(result.count + 1)", typed: typed, lastTyped: lastTyped,
                        request: request))
            }
        }
        guard !result.isEmpty || !request.hasEnoughToWriteFrom else {
            throw ReplyProblem("The note was empty, but the meeting was not.")
        }
        return NoteDocument(summary: summary.onOneLine.trimmingCharacters(in: .whitespaces), blocks: result)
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
            owner: block.kind == .nextStep ? Self.supportedOwner(block.owner, cited: cited, guests: request.guests) : nil)
    }

    private static func blockID(for line: RawLine) -> String { "user-\(line.id)" }

    /// Drops an owner nobody named: it must be said in a cited line or be the person who was speaking.
    private static func supportedOwner(_ owner: String?, cited: [Segment], guests: [Guest]) -> String? {
        guard let owner = owner?.onOneLine.trimmingCharacters(in: .whitespaces), let first = owner.split(separator: " ").first
        else { return nil }
        if owner.lowercased() == "me" { return cited.contains { $0.source == .mic } ? "Me" : nil }
        let words = cited.flatMap { $0.bestText.lowercased().split { !$0.isLetter && !$0.isNumber } }
        if words.contains(where: { $0 == first.lowercased() }) { return owner }
        let isOnlyGuest = guests.count == 1 && guests[0].name?.lowercased().split(separator: " ").first.map(String.init) == first.lowercased()
        return isOnlyGuest && cited.contains { $0.source == .system } ? owner : nil
    }
}

extension NoteRequest {
    /// A few words, such as a greeting before a call drops, can honestly give an empty note.
    private static let fewestWords = 40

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
