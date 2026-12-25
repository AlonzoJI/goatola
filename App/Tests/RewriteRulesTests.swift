import GoatolaKit
import Testing

@MainActor
struct RewriteRulesTests {
    @Test func aNoteWithNothingUnderItCannotBeRewritten() {
        var detail = Sample.meeting
        #expect(RewriteRules.canRewrite(detail))
        detail.segments = []
        detail.screens = []
        #expect(RewriteRules.canRewrite(detail))
        detail.notes?.raw = RawNotes(lines: [RawLine(text: "  ")])
        #expect(!RewriteRules.canRewrite(detail))
    }

    @Test func replacingAGranolaSummaryIsAlwaysWarnedAbout() throws {
        var notes = try #require(Sample.meeting.notes)
        #expect(RewriteRules.warning(for: notes) == nil)
        notes.edited = Sample.note
        #expect(RewriteRules.warning(for: notes)?.contains("edits") == true)
        notes.edited = nil
        notes.provider = nil
        notes.model = "Granola"
        #expect(RewriteRules.warning(for: notes)?.contains("Granola") == true)
    }
}
