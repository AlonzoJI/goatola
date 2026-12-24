import Foundation
import GoatolaKit
import Testing

@testable import GoatolaStore

@Suite struct SearchTests {
    @Test func correctedTextReplacesTheOriginal() async throws {
        let store = try makeStore()
        let detail = try await store.add(Sample.live)
        let misheard = try #require(detail.segments.first { $0.text.contains("supper lee") })
        #expect(try await store.search("supper lee", folderID: nil, dates: nil).map(\.atMs) == [misheard.startMs])

        try await store.setCorrections([misheard.id: "Mostly Supperly, but nobody opens it."])
        #expect(try await store.search("supper lee", folderID: nil, dates: nil).allSatisfy { $0.atMs != misheard.startMs })
        #expect(try await store.search("supperly", folderID: nil, dates: nil).map(\.atMs) == [misheard.startMs])
        #expect(try await store.detail(detail.id)?.segments.first { $0.id == misheard.id }?.text == misheard.text)

        try await store.setCorrections([misheard.id: nil])
        #expect(try await store.search("supperly", folderID: nil, dates: nil).isEmpty)
        #expect(try await store.search("supper lee", folderID: nil, dates: nil).map(\.atMs) == [misheard.startMs])
    }

    @Test func findsTitlesNotesWordsAndScreens() async throws {
        let store = try makeStore()
        try await store.save(Meeting(id: "a", title: "Kiwi", startedAt: .now, status: .recording), guests: nil)
        try await store.saveRawNotes(RawNotes(lines: [RawLine(text: "mango"), RawLine(text: "plum")]), for: "a")
        try await store.append(heard("one\ntwo", at: 1_000), to: "a")
        try await store.append(heard("", at: 2_000), to: "a")
        try await store.append(heard("a papaya", at: 3_000), to: "a")
        try await store.addScreen(CapturedScreen(atMs: 500, imagePath: "/none", text: nil), to: "a")
        try await store.addScreen(CapturedScreen(atMs: 4_000, imagePath: "/none", text: "Fruit\nPêche"), to: "a")

        func find(_ text: String) async throws -> SearchHit? {
            let hits = try await store.search(text, folderID: nil, dates: nil)
            #expect(hits.count == 1)
            return hits.first
        }
        #expect(try await find("kiw") == SearchHit(meetingID: "a", title: "Kiwi", snippet: "Kiwi"))
        #expect(try await find("PLUM")?.snippet == "plum")
        #expect(try await find("two") == SearchHit(meetingID: "a", title: "Kiwi", snippet: "one two", atMs: 1_000))
        #expect(try await find("papaya")?.atMs == 3_000)
        #expect(try await find("peche") == SearchHit(meetingID: "a", title: "Kiwi", snippet: "Fruit Pêche", atMs: 4_000))
    }

    @Test func showsTheLineWithAllTheWords() async throws {
        let store = try makeStore()
        try await store.save(Meeting(id: "a", title: "Call", startedAt: .now, status: .recording), guests: nil)
        for (index, text) in ["next week", "week two is hard", "two of them"].enumerated() {
            try await store.append(heard(text, at: index * 1_000), to: "a")
        }
        #expect(try await store.search("week two", folderID: nil, dates: nil).map(\.atMs) == [1_000])
        #expect(try await store.search("next them", folderID: nil, dates: nil).map(\.atMs) == [0, 2_000])
        #expect(try await store.search("week missing", folderID: nil, dates: nil).isEmpty)
    }

    @Test(arguments: ["", "  ", "??", "\"", "week\"", "AND", "title:week", "week*", "(week", "-week", "NEAR(week", "don't"])
    func anythingTypedIsSafe(text: String) async throws {
        let store = try makeStore()
        try await store.save(Meeting(id: "a", title: "week", startedAt: .now, status: .recording), guests: nil)
        _ = try await store.search(text, folderID: nil, dates: nil)
    }

    @Test func followsFoldersDatesRenamesAndDeletes() async throws {
        let store = try makeStore()
        for detail in Sample.library { try await store.add(detail) }
        func find(_ text: String, folder: String? = nil, dates: Range<Date>? = nil) async throws -> [String] {
            try await store.search(text, folderID: folder, dates: dates).map(\.meetingID)
        }
        #expect(try await find("resume") == ["coffee-chat", "resume-review"])
        #expect(try await find("meal", folder: "career").isEmpty)
        let day = Sample.library[2].meeting.startedAt
        #expect(try await find("resume", dates: day..<day.addingTimeInterval(1)) == ["resume-review"])

        var meeting = Sample.library[2].meeting
        meeting.title = "Portfolio"
        try await store.save(meeting, guests: nil)
        #expect(try await find("resume") == ["coffee-chat"])
        try await store.deleteMeeting("coffee-chat")
        #expect(try await find("resume").isEmpty)
    }

    @Test func aCommonWordShowsOnlyTheFirstMoments() async throws {
        let store = try makeStore()
        try await store.save(Meeting(id: "a", title: "Call", startedAt: .now, status: .transcribing), guests: nil)
        try await store.replaceSegments((0..<50).map { heard("again", at: $0 * 1_000) }, in: "a")
        let hits = try await store.search("again", folderID: nil, dates: nil)
        #expect(hits.map(\.atMs) == (0..<SearchIndex.mostHitsPerMeeting).map { $0 * 1_000 })
    }

    @Test func longLinesAreCutAroundTheMatch() async throws {
        let store = try makeStore()
        try await store.save(Meeting(id: "a", title: "Call", startedAt: .now, status: .recording), guests: nil)
        let filler = String(repeating: "word ", count: 100)
        try await store.append(heard(filler + "needle " + filler), to: "a")
        let snippet = try #require(try await store.search("needle", folderID: nil, dates: nil).first?.snippet)
        #expect(snippet.contains("needle") && snippet.count == 162)
        #expect(snippet.hasPrefix("…") && snippet.hasSuffix("…"))
    }
}
