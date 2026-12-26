import Foundation

/// An invented video about product design questions. The ID leads to no real video.
enum SampleVideo {
    static let videoID = "sampleVid01"
    static let meetingID = Video.meetingID(for: videoID)
    static let lengthMs = 534_000

    /// Start time in seconds and what the captions say.
    private static let lines: [(Int, String)] = [
        (0, "Hi everyone, and welcome back. Today I want to walk through how I answer a product design question, start to finish."),
        (21, "The one we'll use is simple to say. Design a better way for people to look after the plants in their home."),
        (43, "Most people hear that and start listing features. I'd like you to wait, because the first two minutes decide how the rest goes."),
        (66, "Start with the goal. Ask what the company wants out of this. Is it more people using it, or the same people coming back?"),
        (90, "If nobody will tell you, pick one and say why. I'd pick people coming back, because a plant needs care every single week."),
        (114, "Next, name the groups of people. I like three, and I like them to behave differently, not just be different ages."),
        (138, "So I have new plant owners, people who travel a lot and collectors who own more than twenty."),
        (160, "Now choose one. New owners lose a plant in the first month and then they give up. That's the pain I'd go after."),
        (184, "Here is a framework that helps. I call it the moment, the worry and the workaround."),
        (205, "The moment is when it hurts. The worry is what they say to themselves. The workaround is what they do today instead."),
        (229, "For a new owner, the moment is seeing a yellow leaf. The worry is, did I water it too much or too little?"),
        (252, "And the workaround is a web search that gives them ten different answers. So there's your opening."),
        (275, "Only now do we talk about ideas. Give three, and make one of them a bit strange so you have some range."),
        (299, "One, a photo check that tells you what is wrong. Two, a weekly reminder that knows the weather. Three, a neighbor who can look in."),
        (324, "To choose between them I use reach, impact, confidence and effort. People shorten that to RICE."),
        (347, "The photo check wins for me. It meets them at the exact moment they're worried, and we can test it by hand first."),
        (371, "Then talk about how you'd know it works. Give one main metric. Mine is plants still alive after ninety days."),
        (395, "Add one thing you'd watch in case you're fooling yourself. I'd watch how many people ignore the advice."),
        (418, "A strong answer names a tradeoff out loud. Here, being fast matters less than being right, so I'd ship fewer plants and get them right."),
        (443, "A weak answer has a long list of features and no reason for any of them. I see that every week."),
        (466, "Last thing, finish with a summary. One sentence for the user, one for the idea and one for the metric."),
        (489, "Try it tonight with something in your kitchen. Set a timer for twenty minutes and say it out loud."),
        (512, "If it felt messy, that's normal. Mine still do. Thanks for watching, and I'll see you in the next one."),
    ]

    static let passages: [CaptionLine] = lines.enumerated().map { index, line in
        let end = index + 1 < lines.count ? lines[index + 1].0 * 1_000 - 400 : lengthMs
        return CaptionLine(startMs: line.0 * 1_000, endMs: end, text: line.1)
    }

    /// Kept clear of every other sample ID.
    private static let firstID: Int64 = 900_001

    static let segments: [Segment] = passages.enumerated().map { index, passage in
        Segment(
            id: firstID + Int64(index), meetingID: meetingID, source: .system, startMs: passage.startMs,
            endMs: passage.endMs, text: passage.text)
    }

    static func id(atSecond second: Int) -> Int64 {
        guard let index = lines.firstIndex(where: { $0.0 == second }) else {
            preconditionFailure("The sample video has no line at \(second) seconds")
        }
        return firstID + Int64(index)
    }
}

extension Sample {
    /// "How to answer a product design question", with its note written.
    public static let video: MeetingDetail = {
        let id = SampleVideo.meetingID
        let addedAt = date(8, 20, 15)
        let version = videoNotes
        let raw = RawNotes(lines: [
            RawLine(id: "video-raw-1", text: "goal first, before features"),
            RawLine(id: "video-raw-2", text: "moment, worry, workaround"),
            RawLine(id: "video-raw-3", text: "one metric only"),
        ])
        func typed(_ number: Int) -> NoteBlock {
            let line = raw.lines[number - 1]
            return NoteBlock(id: "video-user-\(number)", author: .user, text: line.text, rawLineID: line.id)
        }
        func added(_ id: String, _ text: String, after number: Int, at second: Int) -> NoteBlock {
            NoteBlock(
                id: id, author: .ai, text: text, extendsBlockID: "video-user-\(number)",
                segmentIDs: [SampleVideo.id(atSecond: second)])
        }
        let note = NoteDocument(
            summary: "Start with the goal, then one group and one pain.",
            blocks: [
                typed(1), added("video-ai-1", "When nobody gives you a goal, pick one and say why.", after: 1, at: 90),
                typed(2),
                added("video-ai-2", "The workaround is what people do today instead, so it shows the opening.", after: 2, at: 205),
                typed(3), added("video-ai-3", "The example was plants still alive after ninety days.", after: 3, at: 371),
                NoteBlock(id: "video-ai-4", author: .ai, kind: .heading, text: "Things to try"),
                NoteBlock(
                    id: "video-ai-5", author: .ai, kind: .nextStep, text: "Answer one out loud with a twenty minute timer",
                    segmentIDs: [SampleVideo.id(atSecond: 489)]),
            ])
        return MeetingDetail(
            meeting: Meeting(
                id: id, title: "How to answer a product design question", startedAt: addedAt,
                endedAt: addedAt.addingTimeInterval(Double(SampleVideo.lengthMs) / 1_000), folderID: folders[0].id,
                templateID: version.templateID, templateVersion: version.version, status: .finished),
            folder: folders[0], template: version, segments: SampleVideo.segments,
            notes: MeetingNotes(
                meetingID: id, raw: raw, enhanced: note, provider: .openAI, model: "gpt-6.2-sol",
                updatedAt: addedAt.addingTimeInterval(900)),
            video: Video(videoID: SampleVideo.videoID, channel: "Example Product School", lang: "en"))
    }()

    static let videoNotes = TemplateVersion(
        templateID: "video-notes",
        persona: "Someone who watched this video to learn from it.",
        myPart: .none,
        sections: ["Main ideas", "Terms and frameworks", "Examples", "Things to try"].map {
            TemplateSection(id: $0.lowercased().replacing(" ", with: "-"), title: $0)
        },
        askLive: true, createdAt: date(1, 9, 0))
}
