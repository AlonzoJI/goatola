import Foundation

/// Invented data that matches `design/pictures/`. No real meeting or person is in here.
public enum Sample {
    /// Monday, December 21, 2026 at 3:33 in the afternoon, 12 minutes before Weekly casing.
    public static let now = date(21, 15, 33)

    static func date(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        let parts = DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)
        guard let date = Calendar(identifier: .gregorian).date(from: parts) else {
            preconditionFailure("The sample date is not valid")
        }
        return date
    }

    // MARK: The finished meeting

    /// "Mock product case", as shown on the finished note.
    public static let meeting = MeetingDetail(
        meeting: Meeting(
            id: "mock-product-case", title: "Mock product case",
            startedAt: date(20, 18, 0), endedAt: date(20, 18, 52),
            folderID: "mock-interviews", templateID: "mock-interview", templateVersion: 1,
            myPart: .interviewer, status: .finished, audioPath: "/tmp/goatola-sample/mock-product-case"),
        guests: [guest],
        folder: folders[0],
        template: templateVersions[0],
        segments: SampleTranscript.segments(meetingID: "mock-product-case"),
        notes: MeetingNotes(
            meetingID: "mock-product-case", raw: rawNotes, enhanced: note,
            provider: .openAI, model: "gpt-6.2-sol", updatedAt: date(20, 18, 53)),
        screens: screens(meetingID: "mock-product-case"))

    public static let guest = Guest(name: "Sam Rivera", email: "sam@example.com")

    public static let rawNotes = RawNotes(lines: [
        RawLine(id: "raw-1", text: "good intro, under 2 min"),
        RawLine(id: "raw-2", text: "picked a meal planning app"),
        RawLine(id: "raw-3", text: "3 segments, went with busy parents"),
        RawLine(id: "raw-4", text: "asked about goal late??"),
        RawLine(id: "raw-5", text: "pricing"),
        RawLine(id: "raw-6", text: "no number, ask again", indent: 1),
        RawLine(id: "raw-7", text: "free tier idea was good", indent: 1),
    ])

    public static let note = NoteDocument(
        summary: "Strong structure, but the metrics came late.",
        blocks: [
            typed(1),
            added("ai-1", "Tied past work to why product, then stopped cleanly.", after: 1, at: [34, 62, 88]),
            typed(2),
            typed(3),
            added("ai-2", "The other two were students and people with dietary limits.", after: 3, at: [300]),
            typed(4),
            added("ai-3", "The goal question came after two features were already pitched.", after: 4, at: [566, 668, 750]),
            typed(5, kind: .heading),
            typed(6),
            added("ai-4", "Suggested a monthly price but wanted to test options first.", after: 6, at: [2_040, 2_047], screens: [3]),
            typed(7),
            added("ai-5", "Parents could plan one week without paying.", after: 7, at: [1_776], screens: [3]),
            NoteBlock(id: "ai-6", author: .ai, kind: .heading, text: "For next time"),
            NoteBlock(
                id: "ai-7", author: .ai, kind: .nextStep, text: "Ask for the goal before naming a feature",
                segmentIDs: [SampleTranscript.id(atSecond: 2_420)]),
            NoteBlock(
                id: "ai-8", author: .ai, kind: .nextStep, text: "Give one price and a reason for it",
                segmentIDs: [SampleTranscript.id(atSecond: 2_600)]),
        ])

    private static func typed(_ number: Int, kind: NoteBlockKind = .line) -> NoteBlock {
        let line = rawNotes.lines[number - 1]
        return NoteBlock(
            id: "user-\(number)", author: .user, kind: kind, text: line.text, indent: line.indent,
            rawLineID: line.id)
    }

    private static func added(
        _ id: String, _ text: String, after number: Int, at seconds: [Int], screens: [Int64] = []
    ) -> NoteBlock {
        NoteBlock(
            id: id, author: .ai, text: text, indent: rawNotes.lines[number - 1].indent,
            extendsBlockID: "user-\(number)",
            segmentIDs: seconds.map(SampleTranscript.id(atSecond:)), screenIDs: screens)
    }

    static func screens(meetingID: String) -> [Screen] {
        [
            Screen(
                id: 1, meetingID: meetingID, atMs: 124_000,
                text: "Case prompt\nDesign a product that helps people with something they do every week.\nWho is it for?\nWhat would you build first?"),
            Screen(
                id: 2, meetingID: meetingID, atMs: 864_000,
                text: "Dinners cooked at home each week\nStudents 2\nDietary limits 3\nBusy parents 5\nEveryone else 3"),
            Screen(
                id: 3, meetingID: meetingID, atMs: 1_756_000,
                text: "Pricing\nFree\nOne week of dinners\nMonthly\nEvery week, shared with family"),
        ]
    }

    // MARK: The meeting being recorded

    /// Where the live screens stop, at 18:42.
    public static let liveClockMs = 1_122_000

    /// "Weekly casing", 18:42 in. The same conversation, so it matches the Live and Ask pictures.
    public static let live: MeetingDetail = {
        let id = "weekly-casing"
        return MeetingDetail(
            meeting: Meeting(
                id: id, title: "Weekly casing", startedAt: date(21, 15, 45),
                folderID: "mock-interviews", templateID: "mock-interview", templateVersion: 1,
                myPart: .interviewer, calendarEventID: "event-casing", seriesID: "series-casing",
                status: .recording, audioPath: "/tmp/goatola-sample/weekly-casing"),
            guests: [guest],
            folder: folders[0],
            template: templateVersions[0],
            segments: SampleTranscript.segments(meetingID: id).filter { $0.startMs < liveDraftStartMs },
            notes: MeetingNotes(meetingID: id, raw: rawNotes, updatedAt: date(21, 16, 3)),
            screens: screens(meetingID: id).enumerated().map { index, screen in
                var screen = screen
                screen.id = Int64(index + 101)
                screen.atMs = [124_000, 864_000, 1_050_000][index]
                return screen
            },
            questions: liveQuestions)
    }()

    private static let liveDraftStartMs = 1_115_000

    /// The words still being heard at 18:42.
    public static let liveDraft = HeardSegment(
        source: .system, startMs: liveDraftStartMs, endMs: liveClockMs,
        text: "The bigger question for me is whether they come back in", isFinal: false, rms: 0.08)

    /// The selected line on the Ask screen.
    public static let misheardSegmentID = SampleTranscript.id(atSecond: 1_084)

    public static let corrections = [
        Correction(id: "fix-1", segmentID: misheardSegmentID, heard: "supper lee", suggested: "Supperly"),
        Correction(id: "fix-2", segmentID: misheardSegmentID, heard: "wick two", suggested: "week two"),
        Correction(id: "fix-3", segmentID: misheardSegmentID, heard: "rice", suggested: "RICE"),
    ]

    public static let liveQuestions = [
        Question(
            id: 1, meetingID: "weekly-casing", question: "Did they give a price?",
            answer: "Not yet. They want a free tier, then a monthly price after testing options.",
            sources: [.transcript(segmentID: SampleTranscript.id(atSecond: 1_101), atMs: 1_101_000)]),
        Question(
            id: 2, meetingID: "weekly-casing", atMs: 1_084_000, question: "What is RICE?",
            answer: "A way to rank ideas by reach, impact, confidence and effort. The first three are multiplied, then divided by effort.",
            sources: [.web(title: "RICE", url: riceURL)]),
    ]

    private static let riceURL = URL(
        string: "https://www.intercom.com/blog/rice-simple-prioritization-for-product-managers/")!

    // MARK: Everything else on Today and in the menu bar

    public static let folders = [
        Folder(id: "mock-interviews", name: "Mock interviews"),
        Folder(id: "career", name: "Career"),
        Folder(id: "classes", name: "Classes"),
    ]

    public static let otherMeetings: [MeetingDetail] = [
        short(
            id: "coffee-chat", title: "Coffee chat",
            summary: "Moved into consulting and offered to review your resume.",
            startedAt: date(21, 13, 0), minutes: 27, folder: folders[1], template: 2, calendarEventID: "event-coffee"),
        short(
            id: "resume-review", title: "Resume review",
            summary: "Cut the summary and lead with the startup.",
            startedAt: date(12, 14, 0), minutes: 31, folder: folders[1], template: 2),
        short(
            id: "capstone", title: "Capstone presentation",
            summary: "Demo first, then the architecture slide.",
            startedAt: date(9, 11, 0), minutes: 44, folder: folders[2], template: 2),
    ]

    /// Every finished meeting and one video, newest first.
    public static let library = [otherMeetings[0], meeting, otherMeetings[1], otherMeetings[2], video]

    private static func short(
        id: String, title: String, summary: String, startedAt: Date, minutes: Int, folder: Folder, template: Int,
        calendarEventID: String? = nil
    ) -> MeetingDetail {
        let spoken = [
            "Thanks for making time today.", "Happy to. Where should we start?",
            "Let's go through it from the top.", "The first part works well.",
            "What would you change?", "I'd move the strongest point up.",
        ]
        let seed = title.count
        let count = minutes * 2
        let segments = (0..<count).map { index in
            Segment(
                // Kept clear of the main sample's IDs.
                id: Int64(seed * 10_000 + index), meetingID: id,
                source: (index * seed) % 5 < 2 ? .mic : .system,
                startMs: index * 30_000 + 1_000, endMs: index * 30_000 + 27_000,
                text: spoken[index % spoken.count], rms: 0.05 + Double((index * seed) % 11) / 100)
        }
        let raw = RawNotes(lines: [RawLine(id: "\(id)-raw", text: "follow up next week")])
        let note = NoteDocument(
            summary: summary,
            blocks: [
                NoteBlock(id: "\(id)-user", author: .user, text: raw.lines[0].text, rawLineID: raw.lines[0].id)
            ])
        let version = templateVersions[template]
        let endedAt = startedAt.addingTimeInterval(Double(minutes) * 60)
        return MeetingDetail(
            meeting: Meeting(
                id: id, title: title, startedAt: startedAt, endedAt: endedAt, folderID: folder.id,
                templateID: version.templateID, templateVersion: version.version,
                calendarEventID: calendarEventID, status: .finished),
            guests: [Guest(name: "Alex Kim", email: "alex@example.com")],
            folder: folder, template: version, segments: segments,
            notes: MeetingNotes(
                meetingID: id, raw: raw, enhanced: note, provider: .openAI, model: "gpt-6.2-sol", updatedAt: endedAt))
    }

    public static let calendars = [
        WatchedCalendar(id: "calendar-personal", name: "Personal"),
        WatchedCalendar(id: "calendar-interviews", name: "Interviews"),
        WatchedCalendar(id: "calendar-classes", name: "Classes"),
        WatchedCalendar(id: "calendar-holidays", name: "Holidays"),
    ]

    /// The first three calendars, as pictured in calendar setup.
    public static let watchedCalendars = Array(calendars.prefix(3))

    /// Today's events, in order.
    public static let events = [
        CalendarEvent(
            id: "event-lecture", seriesID: "series-lecture", calendarID: "calendar-classes", title: "Lecture",
            startsAt: date(21, 10, 0), endsAt: date(21, 11, 20), guests: [Guest(name: "Class list")]),
        CalendarEvent(
            id: "event-coffee", calendarID: "calendar-personal", title: "Coffee chat",
            startsAt: date(21, 13, 0), endsAt: date(21, 13, 30), guests: [Guest(name: "Alex Kim", email: "alex@example.com")]),
        CalendarEvent(
            id: "event-casing", seriesID: "series-casing", calendarID: "calendar-interviews", title: "Weekly casing",
            startsAt: date(21, 15, 45), endsAt: date(21, 16, 45), guests: [guest]),
    ]

    // MARK: Templates

    public static let templates = [
        Template(id: "mock-interview", name: "Mock interview feedback"),
        Template(id: "real-interview", name: "Real interview recap"),
        Template(id: "general-meeting", name: "General meeting"),
        Template(id: "lecture", name: "Lecture"),
        Template(id: "video-notes", name: "Video notes"),
    ]

    public static let templateVersions = [
        TemplateVersion(
            templateID: "mock-interview",
            persona: "A product manager interviewing for an APM role. Be direct, use the candidate's own words and score each answer from 1 to 4.",
            myPart: .askEachTime,
            sections: sections([
                "Tell me about yourself", "Product sense", "Strategy", "Metrics", "Strengths",
                "Areas to improve", "Next steps",
            ]),
            askLive: true, createdAt: date(1, 9, 0)),
        TemplateVersion(
            templateID: "real-interview",
            persona: "A candidate writing down what happened while it is fresh.",
            myPart: .candidate, sections: sections(["Questions asked", "How I answered", "What to send"]),
            askLive: false, createdAt: date(1, 9, 0)),
        TemplateVersion(
            templateID: "general-meeting",
            persona: "Someone in the meeting who writes short, plain notes.",
            myPart: .none, sections: sections(["What we decided", "Next steps"]),
            askLive: true, createdAt: date(1, 9, 0)),
        TemplateVersion(
            templateID: "lecture",
            persona: "A student who will study from these notes.",
            myPart: .none, sections: sections(["Main ideas", "Examples", "Questions to look up"]),
            askLive: true, createdAt: date(1, 9, 0)),
        videoNotes,
    ]

    private static func sections(_ titles: [String]) -> [TemplateSection] {
        titles.map { title in
            TemplateSection(id: title.lowercased().replacing(" ", with: "-"), title: title)
        }
    }

    public static let templateFiles = [
        TemplateFile(
            templateID: "mock-interview", name: "Scoring rubric",
            text: "4 is a clear yes. 3 is good with one gap. 2 needs work. 1 did not answer the question."),
        TemplateFile(
            templateID: "mock-interview", name: "Job description",
            text: "An associate product manager who talks to customers, writes specs and works with engineers."),
    ]

    public static let suggestions = [
        TemplateSuggestion(
            id: "suggest-hire", templateID: "mock-interview",
            change: TemplateChange(
                edit: .addSection(TemplateSection(id: "hire-signal", title: "Hire signal"), at: 6),
                headline: "You keep adding a hire signal.",
                reason: "You typed one into 4 of these 6 notes, but the template doesn't ask for it."),
            meetingIDs: ["mock-product-case", "mock-1", "mock-2", "mock-3"]),
        TemplateSuggestion(
            id: "suggest-metrics", templateID: "mock-interview",
            change: TemplateChange(
                edit: .changeInstructions(sectionID: "metrics", text: "Only when discussed."),
                headline: "You often delete metrics.",
                reason: "It was cut from 3 notes where the case never got that far."),
            meetingIDs: ["mock-1", "mock-2", "mock-4"]),
    ]
}
