import Foundation
import GoatolaKit
import Testing

@testable import GranolaImport

private func ready(_ json: String) throws -> ReadyMeeting { try ReadyMeeting(Data(json.utf8)) }

private func reason(_ json: String) -> String? {
    do {
        _ = try ready(json)
        return nil
    } catch { return (error as? BadExport)?.reason }
}

@Suite struct ReadingTests {
    @Test func readsEveryField() throws {
        let meeting = try ready(
            """
            {"id": "a-1", "title": "Coffee", "start": "2026-09-14T15:00:00-04:00",
             "guests": [{"name": "Ana", "email": "ana@example.com"}, {"name": null, "email": ""}, {"name": "Bo"}],
             "privateNotes": "ask about rent", "summary": "### Rent",
             "transcript": [{"at": "15:02:10", "speaker": "me", "text": "Hello there"},
                            {"at": "15:02:12", "speaker": "them", "text": "Hi"}]}
            """)
        #expect(meeting.id == "granola-a-1")
        #expect(meeting.startedAt == Date(timeIntervalSince1970: 1_789_412_400))
        #expect(meeting.guests == [Guest(name: "Ana", email: "ana@example.com"), Guest(name: "Bo")])
        #expect(meeting.segments.map(\.source) == [.mic, .system])
        #expect(meeting.segments.map(\.startMs) == [0, 2_000])
        #expect(meeting.segments.map(\.endMs) == [800, 2_400])
        #expect(meeting.endedAt == meeting.startedAt.addingTimeInterval(2.4))
    }

    @Test func onlyIDAndStartAreNeeded() throws {
        let meeting = try ready(#"{"id": "a", "start": "2026-09-14T15:00Z", "transcript": null, "new": 1}"#)
        #expect(meeting.title == "Untitled meeting")
        #expect(meeting.segments.isEmpty && meeting.raw.lines.isEmpty && meeting.endedAt == nil)
    }

    @Test func saysWhatIsWrongWithoutRepeatingTheMeeting() {
        #expect(reason(#"{"id": "a", "title": "Secr"#) == "it is not complete JSON")
        #expect(reason("") == "it is not complete JSON")
        #expect(reason("[]") == "it does not hold one meeting")
        #expect(reason(#"{"id": "a"}"#) == "start is missing")
        #expect(reason(#"{"id": "a", "start": "2026-09-14T15:00:00Z", "summary": 4}"#) == "summary is not in the expected form")
        #expect(
            reason(#"{"id": "a", "start": "2026-09-14T15:00:00Z", "transcript": [{"text": "x"}, {}]}"#)
                == "transcript 2 text is missing")
        for start in ["2026-09-14 15:00", "2026-09-14T15:00:00", "2026-13-41T15:00:00Z", "secret"] {
            #expect(reason(#"{"id": "a", "start": "\#(start)"}"#) == "start is not a date and time with a time zone")
        }
        for id in ["", "../../a", "a b"] {
            #expect(reason(#"{"id": "\#(id)", "start": "2026-09-14T15:00:00Z"}"#)?.hasPrefix("id can only") == true)
        }
    }

    @Test func placesTurnsInTime() throws {
        func starts(_ times: [String?]) throws -> [Int] {
            let turns = times.map { ["speaker": "me", "text": "one two", "at": $0] }
            let meeting: [String: Any] = [
                "id": "a", "start": "2026-09-14T23:00:00-04:00",
                "transcript": turns.map { $0.compactMapValues(\.self) },
            ]
            return try ReadyMeeting(JSONSerialization.data(withJSONObject: meeting)).segments.map(\.startMs)
        }
        // With no times, each turn follows the last.
        #expect(try starts([nil, nil, nil]) == [0, 800, 1_600])
        #expect(try starts(["23:00:00", nil, "around noon", "23:00:09"]) == [0, 800, 1_600, 9_000])
        // Past midnight, with and without the date.
        #expect(try starts(["23:59:59", "00:00:01"]) == [0, 2_000])
        #expect(try starts(["23:59:59", "2026-09-15T00:00:01-04:00"]) == [0, 2_000])
        // The order in the file wins over a time that goes back.
        #expect(try starts(["23:10:05", "23:10:03", "23:10:08"]) == [0, 0, 3_000])
    }

    @Test func keepsOtherSpeakerLabels() throws {
        let meeting = try ready(
            """
            {"id": "a", "start": "2026-09-14T15:00:00Z", "transcript": [
              {"speaker": "Speaker A", "text": "One"}, {"speaker": "Microphone", "text": "Two"},
              {"speaker": "System audio", "text": "Three"}, {"speaker": "Speaker B", "text": "  "}, {"text": "Four"}]}
            """)
        #expect(meeting.segments.map(\.text) == ["Speaker A: One", "Two", "Three", "Four"])
        #expect(meeting.segments.map(\.source) == [.system, .mic, .system, .system])
    }

    @Test func keepsOddCharactersAndDropsControls() throws {
        let meeting = try ready(
            #"{"id": "a", "title": "Caf\u00e9 \ud83d\udc10\u0000 \u0645\u0631\u062d\u0628\u0627\nplan", "start": "2026-09-14T15:00:00Z", "privateNotes": "a\u0002b \"q\"\r\n\t- 100% <b>'; DROP", "transcript": [{"text": "one\u2028two"}]}"#)
        #expect(meeting.title == "Café 🐐 مرحبا plan")
        #expect(meeting.raw.lines.map(\.text) == ["ab \"q\"", "100% <b>'; DROP"])
        #expect(meeting.raw.lines.map(\.indent) == [0, 1])
        #expect(meeting.segments.map(\.text) == ["one two"])
    }
}

@Suite struct OutlineTests {
    @Test func bulletsBecomeIndents() {
        let lines = OutlineLine.lines(in: "- a\n  - b\n      - c\n  - d\n\n\t* e\nplain\n1. f\n-\n-g")
        #expect(lines.map(\.text) == ["a", "b", "c", "d", "e", "plain", "1. f", "-g"])
        #expect(lines.map(\.indent) == [0, 1, 2, 1, 2, 0, 0, 0])
    }

    @Test func typedWordsStayAsTheyWere() {
        #expect(RawNotes(markdown: "# Plan\n- [ ] **call** Ana").lines.map(\.text) == ["# Plan", "[ ] **call** Ana"])
    }

    @Test func summaryBecomesANote() {
        let typed = RawNotes(markdown: "- rent?\n  - ask Bo")
        let note = NoteDocument(
            granolaSummary: "### Budget\n\n- **Rent** went up\n  - By 4%\n---\n### Next Steps\n- Call Ana\n  - After lunch\n- [x] Pay Bo",
            typed: typed)
        #expect(
            note.blocks.map(\.text) == [
                "Budget", "Rent went up", "By 4%", "Next Steps", "Call Ana", "After lunch", "Pay Bo", "My notes",
                "rent?", "ask Bo",
            ])
        #expect(
            note.blocks.map(\.kind) == [
                .heading, .line, .line, .heading, .nextStep, .line, .nextStep, .heading, .line, .line,
            ])
        #expect(note.blocks.map(\.indent) == [0, 0, 1, 0, 0, 1, 0, 0, 0, 1])
        #expect(note.blocks.filter(\.isDone).map(\.text) == ["Pay Bo"])
        #expect(note.blocks.suffix(2).allSatisfy { $0.author == .user })
        #expect(note.blocks.suffix(2).map(\.rawLineID) == typed.lines.map(\.id))
        #expect(NoteDocument(granolaSummary: " \n", typed: typed).blocks.isEmpty)
    }
}
