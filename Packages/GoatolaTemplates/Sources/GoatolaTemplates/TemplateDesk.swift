import Foundation
import GoatolaKit

/// A suggested change beside the meetings that led to it.
public struct SuggestedChange: Sendable, Hashable, Identifiable {
    public var suggestion: TemplateSuggestion
    /// Newest first. Meetings that were deleted since are left out.
    public var meetings: [MeetingRow]
    /// Says yes, such as "Add hire signal".
    public var accept: String
    /// Says no, such as "Leave it out".
    public var refuse: String

    public var id: String { suggestion.id }
}

/// Everything the Templates screen shows about one template.
public struct TemplatePage: Sendable, Hashable {
    public var template: Template
    /// Newest first, so the first one is in use.
    public var versions: [TemplateVersion]
    public var files: [TemplateFile]
    public var changes: [SuggestedChange]
    /// How many kept notes Goatola compared.
    public var noteCount: Int
    /// The folder all of those notes are in, if they share one.
    public var folderName: String?

    public var current: TemplateVersion { versions[0] }
}

/// Reads, saves and learns templates. Only `save`, `restore`, `accept` and `create` change one.
public struct TemplateDesk: Sendable {
    private let store: any MeetingStore

    public init(store: any MeetingStore) { self.store = store }

    // MARK: Reading

    public func templates() async throws -> [Template] { try await store.templates() }

    /// Looks for new suggestions first, so the page is up to date.
    public func page(for templateID: String) async throws -> TemplatePage {
        let versions = try await store.templateVersions(templateID)
        guard let template = try await store.templates().first(where: { $0.id == templateID }), let current = versions.first
        else { throw StoreError.notFound(templateID) }
        let notes = try await keptNotes(for: current)
        try await learn(current, from: notes.map(\.pair))
        let folders = Set(notes.map(\.detail.folder))
        return TemplatePage(
            template: template, versions: versions, files: try await store.templateFiles(templateID),
            changes: try await openChanges(for: current), noteCount: notes.count,
            folderName: folders.count == 1 ? folders.first??.name : nil)
    }

    private struct KeptNote {
        var detail: MeetingDetail
        var pair: NotePair
    }

    /// The newest notes that count, up to ten for each part.
    private func keptNotes(for version: TemplateVersion) async throws -> [KeptNote] {
        let rows = try await store.meetings(MeetingFilter(templateID: version.templateID, limit: 200))
        var kept: [KeptNote] = []
        var counts: [MyPart?: Int] = [:]
        for row in rows {
            let part = row.meeting.myPart
            guard version.myPart.learns(from: part), counts[part, default: 0] < NoteShapeLearner.window else { continue }
            guard let detail = try await store.detail(row.id), let notes = detail.notes, let written = notes.enhanced,
                let best = notes.best
            else { continue }
            counts[part, default: 0] += 1
            kept.append(
                KeptNote(detail: detail, pair: NotePair(meetingID: row.id, myPart: part, written: written, kept: best)))
        }
        return version.myPart == .askEachTime ? kept : Array(kept.prefix(NoteShapeLearner.window))
    }

    // MARK: Suggestions

    private func learn(_ version: TemplateVersion, from notes: [NotePair]) async throws {
        let saved = try await store.suggestions(version.templateID)
        let found = try await NoteShapeLearner().suggestions(
            for: version, from: notes, refused: saved.filter { $0.status == .refused })
        for suggestion in found {
            let same = saved.filter { version.isSame($0.change, suggestion.change) }
            if var open = same.first(where: { $0.status == .open }) {
                open.change = suggestion.change
                open.meetingIDs = suggestion.meetingIDs
                if !saved.contains(open) { try await store.saveSuggestion(open) }
            } else {
                // Jared took this one and has since undone it, so the same notes must not bring it back.
                let used = Set(same.filter { $0.status == .accepted }.flatMap(\.meetingIDs))
                guard used.isEmpty || suggestion.meetingIDs.count(where: { !used.contains($0) }) >= NoteShapeLearner.enough
                else { continue }
                try await store.saveSuggestion(suggestion)
            }
        }
    }

    private func openChanges(for version: TemplateVersion) async throws -> [SuggestedChange] {
        let saved = try await store.suggestions(version.templateID)
        let refusals = Refusals(saved.filter { $0.status == .refused }, for: version)
        let open = saved.filter { suggestion in
            suggestion.status == .open
                // A template that already says this, or lost the section since, has nothing to change.
                && NoteShapeLearner().apply(suggestion.change, to: version) != version
                && !refusals.covers(version.key(of: suggestion.change), for: suggestion.change.myPart)
        }
        let forBoth = Set(open.filter { $0.change.myPart == nil }.map { version.key(of: $0.change) })
        let rows = open.isEmpty ? [] : try await store.meetings(MeetingFilter(templateID: version.templateID, limit: 200))
        return open.filter { $0.change.myPart == nil || !forBoth.contains(version.key(of: $0.change)) }
            .map { suggestion in
                let buttons = version.buttons(for: suggestion.change)
                return SuggestedChange(
                    suggestion: suggestion, meetings: rows.filter { suggestion.meetingIDs.contains($0.id) },
                    accept: buttons.accept, refuse: buttons.refuse)
            }
    }

    /// Changes the version in use now, even if it was edited after the suggestion was made.
    public func accept(_ suggestion: TemplateSuggestion) async throws {
        let (template, current) = try await latest(suggestion.templateID)
        let changed = NoteShapeLearner().apply(suggestion.change, to: current)
        if changed != current { try await add(changed, named: template.name) }
        try await mark(suggestion, .accepted)
    }

    /// The same change is not suggested again.
    public func refuse(_ suggestion: TemplateSuggestion) async throws { try await mark(suggestion, .refused) }

    private func mark(_ suggestion: TemplateSuggestion, _ status: SuggestionStatus) async throws {
        var suggestion = suggestion
        suggestion.status = status
        try await store.saveSuggestion(suggestion)
    }

    // MARK: Editing

    /// Adds a version. Saving without a change adds none.
    public func save(_ version: TemplateVersion) async throws {
        let (template, current) = try await latest(version.templateID)
        var tidied = version.tidied
        tidied.version = current.version
        tidied.createdAt = current.createdAt
        if tidied != current { try await add(tidied, named: template.name) }
    }

    /// Puts an earlier version back as the newest one. Nothing in between is lost.
    public func restore(_ version: TemplateVersion) async throws { try await save(version) }

    private func latest(_ templateID: String) async throws -> (Template, TemplateVersion) {
        guard let template = try await store.templates().first(where: { $0.id == templateID }),
            let current = try await store.templateVersions(templateID).first
        else { throw StoreError.notFound(templateID) }
        return (template, current)
    }

    @discardableResult
    private func add(_ version: TemplateVersion, named name: String) async throws -> Template {
        var version = version
        version.createdAt = .now
        return try await store.saveTemplate(named: name, version)
    }

    /// Two files can't share a name, so a second one gets a number.
    public func addFile(_ file: ContextFile, to templateID: String) async throws {
        let files = try await store.templateFiles(templateID)
        let names = Set(files.map(\.name))
        var name = file.name
        var number = 2
        while names.contains(name) {
            name = "\(file.name) \(number)"
            number += 1
        }
        try await store.setTemplateFiles(files + [TemplateFile(templateID: templateID, name: name, text: file.text)], for: templateID)
    }

    public func removeFile(named name: String, from templateID: String) async throws {
        try await store.setTemplateFiles(try await store.templateFiles(templateID).filter { $0.name != name }, for: templateID)
    }

    // MARK: Making one

    /// Meetings with a finished note, newest first.
    public func meetingsToLearnFrom() async throws -> [MeetingRow] {
        try await store.meetings(MeetingFilter(limit: 200)).filter { $0.meeting.status == .finished }
    }

    /// Builds a template and saves nothing.
    public func draft(from meetingIDs: [String]) async throws -> TemplateVersion {
        var titles: [String] = []
        for template in try await store.templates() {
            titles += try await store.templateVersions(template.id).first?.titles ?? []
        }
        var details: [MeetingDetail] = []
        for id in meetingIDs { if let detail = try await store.detail(id) { details.append(detail) } }
        var version = try await NoteShapeLearner(knownTitles: titles).makeTemplate(from: details.compactMap(\.notes?.best))
        let parts = Set(details.map { $0.meeting.myPart })
        version.myPart =
            switch parts {
            case [.interviewer]: .interviewer
            case [.candidate]: .candidate
            case [nil], []: .none
            default: .askEachTime
            }
        // One real interview among them keeps Ask closed until recording stops.
        version.askLive = !details.isEmpty && details.allSatisfy { $0.template?.askLive == true }
        return version
    }

    /// Saves a new template. The name is used as typed.
    public func create(_ version: TemplateVersion, named name: String) async throws -> Template {
        try await add(version.tidied, named: name.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

extension TemplatePart {
    fileprivate func learns(from part: MyPart?) -> Bool {
        switch self {
        case .interviewer: part != .candidate
        case .candidate: part != .interviewer
        case .askEachTime: part != nil
        case .none: part == nil
        }
    }
}

extension TemplateVersion {
    /// Without stray spaces or sections that have no name.
    public var tidied: TemplateVersion {
        var version = self
        version.persona = persona.trimmingCharacters(in: .whitespacesAndNewlines)
        version.sections = sections.compactMap { section in
            var section = section
            section.title = section.title.trimmingCharacters(in: .whitespacesAndNewlines)
            section.instructions = section.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
            return section.title.isEmpty ? nil : section
        }
        return version
    }

    fileprivate func isSame(_ one: TemplateChange, _ other: TemplateChange) -> Bool {
        key(of: one) == key(of: other) && (one.myPart == other.myPart || one.myPart == nil || other.myPart == nil)
    }

    /// What the two buttons under a suggestion say.
    func buttons(for change: TemplateChange) -> (accept: String, refuse: String) {
        switch change.edit {
        case .addSection(let section, _): return ("Add \(section.title.insideASentence)", "Leave \(section.title.isPlural ? "them" : "it") out")
        case .dropSection(let id):
            let title = index(of: id).map { sections[$0].title.insideASentence } ?? "it"
            return ("Drop \(title)", "Always keep \(title.isPlural ? "them" : "it")")
        case .moveSection: return ("Change the order", "Keep the order")
        case .changeInstructions(_, let text), .changePersona(let text):
            switch Phrase.last(in: text, titles: titles)?.kind {
            case .whenDiscussed: return ("Only when discussed", "Always keep it")
            case .only: return ("Leave it out of those", "Always keep it")
            case .before, .after: return ("Change the order", "Keep the order")
            case .shorter, .noteShorter: return ("Write less", "Keep the length")
            case .longer, .noteLonger: return ("Write more", "Keep the length")
            case .direct: return ("Be more direct", "Keep the wording")
            case .softer: return ("Say when it’s a guess", "Keep the wording")
            case .firstPerson: return ("Write as me", "Keep the wording")
            case nil: return ("Change it", "Leave it as it is")
            }
        }
    }
}
