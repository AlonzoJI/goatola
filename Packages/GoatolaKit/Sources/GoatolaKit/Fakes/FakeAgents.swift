import Foundation

/// Knows the sample's three misheard words, plus anything in the word list.
public struct FakeTranscriptCorrector: TranscriptCorrector {
    public init() {}

    public func suggest(for segments: [Segment], context: CorrectionContext) async throws -> [Correction] {
        let known = context.wordList + Sample.corrections.map { WordFix(heard: $0.heard, correct: $0.suggested) }
        return segments.flatMap { segment in
            var seen = Set<String>()
            return known
                .filter { seen.insert($0.heard).inserted && replacing($0.heard, $0.correct, in: segment.bestText) != nil }
                .map {
                    Correction(
                        id: "\(segment.id)-\($0.heard)", segmentID: segment.id, heard: $0.heard, suggested: $0.correct)
                }
        }
    }

    public func edits(for corrections: [Correction], scope: CorrectionScope, in segments: [Segment]) -> [SegmentEdit] {
        segments.compactMap { segment in
            var text = segment.bestText
            for correction in corrections where scope == .everywhere || correction.segmentID == segment.id {
                text = replacing(correction.heard, correction.suggested, in: text) ?? text
            }
            guard text != segment.bestText else { return nil }
            return SegmentEdit(segmentID: segment.id, before: segment.correctedText, after: text)
        }
    }

    /// Replaces whole words only. Returns nil when there is nothing to replace.
    private func replacing(_ heard: String, _ correct: String, in text: String) -> String? {
        let pattern = "\\b\(NSRegularExpression.escapedPattern(for: heard))\\b"
        guard text.range(of: pattern, options: .regularExpression) != nil else { return nil }
        return text.replacingOccurrences(
            of: pattern, with: NSRegularExpression.escapedTemplate(for: correct), options: .regularExpression)
    }
}

/// Answers the two questions on the Ask screen and finds nothing for any other.
public struct FakeAskAgent: AskAgent {
    public init() {}

    public func answer(_ request: AskRequest) async throws -> Answer {
        guard request.meeting.isAskOpen else { throw AskError.closedWhileRecording }
        let match = Sample.liveQuestions.first {
            $0.question.caseInsensitiveCompare(request.question) == .orderedSame
        }
        let sources = (match?.sources ?? []).filter { source in
            if case .web = source { request.searchWeb } else { true }
        }
        guard let answer = match?.answer, !sources.isEmpty else {
            return Answer(text: "Nothing solid turned up for that.", sources: [])
        }
        return Answer(text: answer, sources: sources)
    }

    public func heardQuestions(in segments: [Segment]) async throws -> [HeardQuestion] {
        segments
            .filter { $0.source == .system && $0.bestText.hasSuffix("?") }
            .map { HeardQuestion(atMs: $0.startMs, text: $0.bestText) }
    }
}

public struct FakeTemplateLearner: TemplateLearner {
    public init() {}

    /// Returns the sample suggestions once there are 3 notes to learn from.
    public func suggestions(
        for template: TemplateVersion, from notes: [NotePair], refused: [TemplateSuggestion]
    ) async throws -> [TemplateSuggestion] {
        guard notes.count >= 3 else { return [] }
        let refusedEdits = Set(refused.map(\.change.edit))
        return Sample.suggestions
            .filter { !refusedEdits.contains($0.change.edit) }
            .map { suggestion in
                var suggestion = suggestion
                suggestion.templateID = template.templateID
                suggestion.meetingIDs = notes.prefix(3).map(\.meetingID)
                return suggestion
            }
    }

    public func apply(_ change: TemplateChange, to version: TemplateVersion) -> TemplateVersion {
        var version = version
        func index(_ id: String) -> Int? { version.sections.firstIndex { $0.id == id } }
        switch change.edit {
        case .addSection(let section, let position):
            version.sections.insert(section, at: min(max(position, 0), version.sections.count))
        case .dropSection(let id):
            version.sections.removeAll { $0.id == id }
        case .moveSection(let id, let position):
            guard let from = index(id) else { break }
            let section = version.sections.remove(at: from)
            version.sections.insert(section, at: min(max(position, 0), version.sections.count))
        case .changeInstructions(let id, let text):
            guard let position = index(id) else { break }
            version.sections[position].instructions = text
        case .changePersona(let text):
            version.persona = text
        }
        return version
    }

    public func makeTemplate(from notes: [NoteDocument]) async throws -> TemplateVersion {
        TemplateVersion(
            templateID: UUID().uuidString, persona: "Someone who writes short, plain notes.", myPart: .none,
            sections: [TemplateSection(title: "Main points"), TemplateSection(title: "Next steps")],
            askLive: true, createdAt: .now)
    }
}
