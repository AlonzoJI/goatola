import Foundation
import GRDB
import GoatolaKit

/// The templates a library starts with. Jared can edit all of them.
enum StartingTemplates {
    /// The first four.
    static func insert(_ db: Database) throws {
        for (name, version) in all { try insert(db, name, version) }
    }

    /// Came later, with videos.
    static func insertVideoNotes(_ db: Database) throws {
        try insert(
            db, "Video notes",
            template(
                "video-notes",
                persona: "Someone who watched this video to learn from it. Explain each idea simply and keep the speaker's own terms.",
                myPart: .none,
                sections: [
                    ("Main ideas", "Each idea in a line or two, in the order it came up."),
                    ("Terms and frameworks", "Each one by name, with what it means and when to use it."),
                    ("Examples", "The examples used and what each one shows."),
                    ("Things to try", "What to practice or look up after watching."),
                ],
                askLive: true))
    }

    private static func insert(_ db: Database, _ name: String, _ version: TemplateVersion) throws {
        try db.execute(
            sql: "INSERT INTO templates (id, name, current_version) VALUES (?, ?, ?)",
            arguments: [version.templateID, name, version.version])
        try version.insert(db)
    }

    private static let all: [(String, TemplateVersion)] = [
        (
            "Mock interview feedback",
            template(
                "mock-interview",
                persona: "A product manager interviewing for an APM role. Be direct, use the candidate's own words and score each answer from 1 to 4.",
                myPart: .askEachTime,
                sections: [
                    ("Tell me about yourself", "What landed, what ran long and a score from 1 to 4."),
                    ("Product sense", "The user, the problem and the idea they chose, with a score from 1 to 4."),
                    ("Strategy", "How they weighed the market and the tradeoffs, with a score from 1 to 4."),
                    ("Metrics", "What they would measure and why, with a score from 1 to 4."),
                    ("Strengths", "What to keep doing, each with a moment that shows it."),
                    ("Areas to improve", "What to change, each with a moment that shows it."),
                    ("Next steps", "What to practice before the next one."),
                ],
                askLive: true)
        ),
        (
            "Real interview recap",
            template(
                "real-interview",
                persona: "A candidate writing down what happened while it is fresh. Keep to what was said and do not guess at the result.",
                myPart: .candidate,
                sections: [
                    ("Questions asked", "Every question, in order and as close to their words as possible."),
                    ("How I answered", "The main point of each answer and anything left out."),
                    ("What I learned", "What they said about the team, the role and the process."),
                    ("What to send", "Thank you notes, anything promised and any dates they gave."),
                ],
                askLive: false)
        ),
        (
            "General meeting",
            template(
                "general-meeting",
                persona: "Someone in the meeting who writes short, plain notes for people who missed it.",
                myPart: .none,
                sections: [
                    ("What we talked about", "One short line for each topic."),
                    ("What we decided", "Only things that were agreed."),
                    ("Open questions", "What still needs an answer."),
                    ("Next steps", "Name a person only when someone said who would do it."),
                ],
                askLive: true)
        ),
        (
            "Lecture",
            template(
                "lecture",
                persona: "A student who will study from these notes. Explain each idea simply and keep the lecturer's definitions exact.",
                myPart: .none,
                sections: [
                    ("Main ideas", "Each idea with its definition, in the order it was taught."),
                    ("Examples", "The examples used and what each one shows."),
                    ("Dates and assignments", "Only when they were mentioned."),
                    ("Questions to look up", "Anything that was unclear or left open."),
                ],
                askLive: true)
        ),
    ]

    private static func template(
        _ id: String, persona: String, myPart: TemplatePart, sections: [(String, String)], askLive: Bool
    ) -> TemplateVersion {
        TemplateVersion(
            templateID: id, persona: persona, myPart: myPart,
            sections: sections.map { title, instructions in
                TemplateSection(
                    id: title.lowercased().replacing(" ", with: "-"), title: title, instructions: instructions)
            },
            askLive: askLive, createdAt: .now)
    }
}
