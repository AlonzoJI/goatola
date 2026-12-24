import Foundation

/// The part Jared played in one meeting.
public enum MyPart: String, Codable, Sendable, CaseIterable {
    case interviewer
    case candidate
}

/// The part a template assumes.
public enum TemplatePart: String, Codable, Sendable, CaseIterable {
    case interviewer
    case candidate
    case askEachTime
    /// For meetings and lectures, where nobody is interviewing.
    case none
}

public struct Template: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public var currentVersion: Int

    public init(id: String = UUID().uuidString, name: String, currentVersion: Int = 1) {
        self.id = id
        self.name = name
        self.currentVersion = currentVersion
    }
}

public struct TemplateSection: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var title: String
    /// What to write, such as "Only when it was discussed". May be empty.
    public var instructions: String

    public init(id: String = UUID().uuidString, title: String, instructions: String = "") {
        self.id = id
        self.title = title
        self.instructions = instructions
    }
}

public struct TemplateVersion: Codable, Sendable, Hashable {
    public var templateID: String
    public var version: Int
    public var persona: String
    public var myPart: TemplatePart
    public var sections: [TemplateSection]
    /// Whether Ask is open while recording. False for real interviews.
    public var askLive: Bool
    public var createdAt: Date

    public init(
        templateID: String, version: Int = 1, persona: String, myPart: TemplatePart,
        sections: [TemplateSection], askLive: Bool, createdAt: Date
    ) {
        self.templateID = templateID
        self.version = version
        self.persona = persona
        self.myPart = myPart
        self.sections = sections
        self.askLive = askLive
        self.createdAt = createdAt
    }
}

public struct TemplateFile: Codable, Sendable, Hashable {
    public var templateID: String
    public var name: String
    public var text: String

    public init(templateID: String, name: String, text: String) {
        self.templateID = templateID
        self.name = name
        self.text = text
    }
}

public enum TemplateEdit: Codable, Sendable, Hashable {
    case addSection(TemplateSection, at: Int)
    case dropSection(id: String)
    case moveSection(id: String, to: Int)
    /// Also covers the length of a section.
    case changeInstructions(sectionID: String, text: String)
    /// Also covers tone.
    case changePersona(String)
}

/// Stored as `change_json`.
public struct TemplateChange: Codable, Sendable, Hashable {
    public var edit: TemplateEdit
    /// The part this was learned from. Nil when it applies to both.
    public var myPart: MyPart?
    public var headline: String
    public var reason: String

    public init(edit: TemplateEdit, myPart: MyPart? = nil, headline: String, reason: String) {
        self.edit = edit
        self.myPart = myPart
        self.headline = headline
        self.reason = reason
    }
}

public enum SuggestionStatus: String, Codable, Sendable {
    case open
    case accepted
    case refused
}

public struct TemplateSuggestion: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var templateID: String
    public var change: TemplateChange
    /// The meetings that led to this suggestion.
    public var meetingIDs: [String]
    public var status: SuggestionStatus

    public init(
        id: String = UUID().uuidString, templateID: String, change: TemplateChange,
        meetingIDs: [String], status: SuggestionStatus = .open
    ) {
        self.id = id
        self.templateID = templateID
        self.change = change
        self.meetingIDs = meetingIDs
        self.status = status
    }
}
