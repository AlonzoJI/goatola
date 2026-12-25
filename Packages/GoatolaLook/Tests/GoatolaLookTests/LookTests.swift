import AppKit
import GoatolaKit
import SwiftUI
import Testing

@testable import GoatolaLook

private func hex(_ color: Palette, _ name: NSAppearance.Name) throws -> String {
    var hex = ""
    try #require(NSAppearance(named: name)).performAsCurrentDrawingAppearance {
        guard let color = color.nsColor.usingColorSpace(.sRGB) else { return }
        hex = [color.redComponent, color.greenComponent, color.blueComponent]
            .map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined()
    }
    return hex
}

@Test(arguments: [
    (Palette.ground, "FFFFFF", "181816"), (.ink, "1A1A1A", "F4F4F1"), (.gray, "6B6B6B", "A6A6A0"),
    (.headlineGray, "767676", "94948E"), (.marigold, "FFC21A", "FFC21A"), (.marigoldRing, "F5B400", "F5B400"),
    (.highlight, "FFE08A", "5A4600"), (.quietButton, "F0F0EE", "2E2E2B"),
])
func colorsMatchTheSpec(color: Palette, light: String, dark: String) throws {
    #expect(try hex(color, .aqua) == light)
    #expect(try hex(color, .darkAqua) == dark)
}

@Test(arguments: Palette.allCases) func everyColorIsInThePackage(color: Palette) {
    #expect(NSColor(named: color.rawValue, bundle: .module) != nil)
}

@Test(arguments: LookTextStyle.named.map(\.1)) func everyStyleUsesGeist(style: LookTextStyle) {
    #expect(style.nsFont().familyName?.hasPrefix("Geist") == true)
    #expect(style.nsFont(scale: 2).pointSize == style.size * 2)
}

@MainActor @Test func textFollowsLargerSettings() throws {
    func height(_ size: DynamicTypeSize) throws -> CGFloat {
        try #require(ImageRenderer(content: Text("Words").textStyle(.note).dynamicTypeSize(size)).nsImage).size.height
    }
    #expect(try height(.accessibility2) > height(.large) * 1.5)
}

@Test func addedSentencesFollowTheLineTheyExtend() throws {
    let note = try #require(Sample.meeting.notes?.enhanced)
    let lines = NoteLineContent.lines(in: note)
    #expect(lines.flatMap { [$0.typed].compactMap(\.self) + $0.added }.count == note.blocks.count)
    #expect(lines.first?.typed?.text == "good intro, under 2 min")
    #expect(lines.first?.added.map(\.id) == ["ai-1"])
    #expect(lines.last?.kind == .nextStep)
}

@MainActor @Test func noteTextKeepsTypedWords() {
    let typed = NoteBlock(id: "u", author: .user, text: "good intro")
    let sourced = NoteBlock(id: "a", author: .ai, text: "Stopped cleanly.", extendsBlockID: "u", segmentIDs: [4])
    let unsourced = NoteBlock(id: "b", author: .ai, text: "No source.", extendsBlockID: "u")
    let line = NoteLine(
        NoteLineContent(typed: typed, added: [sourced, unsourced]), selectedBlockID: "a", onSelect: { _ in })
    #expect(line.pieces.map(\.words) == ["good intro.", "Stopped cleanly.", "No source."])
    #expect(line.pieces.map(\.color) == [.ink, .highlightText, .gray])
    #expect(NoteLine.hasSource(sourced))
    #expect(!NoteLine.hasSource(unsourced))
    #expect(NoteLine(NoteLineContent(typed: typed), onSelect: { _ in }).pieces.map(\.words) == ["good intro"])
}

@MainActor @Test func onlyTypedHeadingsAreInInk() {
    func colors(_ author: NoteAuthor) -> [Palette] {
        let heading = NoteBlock(author: author, kind: .heading, text: "Pricing")
        let content = NoteLineContent.lines(in: NoteDocument(summary: "", blocks: [heading]))
        return content.flatMap { NoteLine($0, onSelect: { _ in }).pieces.map(\.color) }
    }
    #expect(colors(.user) == [.ink])
    #expect(colors(.ai) == [.gray])
}

@Test func datesAndTimesReadPlainly() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = Locale(identifier: "en_US")
    func daysAgo(_ days: Int) throws -> Date { try #require(calendar.date(byAdding: .day, value: -days, to: Sample.now)) }
    #expect(LookFormat.day(Sample.now, now: Sample.now, calendar: calendar) == "Today")
    #expect(try LookFormat.day(daysAgo(1), now: Sample.now, calendar: calendar) == "Yesterday")
    #expect(try LookFormat.day(daysAgo(9), now: Sample.now, calendar: calendar).contains("12"))
    #expect(try LookFormat.day(daysAgo(400), now: Sample.now, calendar: calendar).contains("2025"))
    #expect(LookFormat.clock(Sample.liveClockMs) == "18:42")
    #expect(LookFormat.clock(3_909_000) == "1:05:09")
    #expect(LookFormat.length(minutes: 61) == "1 hour 1 minute")
}
