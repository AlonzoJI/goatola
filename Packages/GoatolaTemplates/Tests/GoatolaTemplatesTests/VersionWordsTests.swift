import GoatolaKit
import Testing

@testable import GoatolaTemplates

@Test func saysWhatAVersionChanged() {
    var version = mock
    #expect(version.whatChanged(since: nil) == "The first version")
    #expect(version.whatChanged(since: mock) == "No changes")
    version.sections.append(TemplateSection(title: "Hire signal"))
    version.sections.removeAll { $0.id == "metrics" }
    version.sections.swapAt(0, 1)
    version.sections[2].instructions = "Say why."
    version.persona = "A lead."
    #expect(
        version.whatChanged(since: mock)
            == "Added hire signal, dropped metrics, edited strategy, changed the order and changed who takes the notes")
}
