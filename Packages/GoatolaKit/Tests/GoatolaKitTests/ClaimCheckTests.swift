import GoatolaKit
import Testing

@Suite struct ClaimCheckTests {
    private let check = ClaimCheck(mentioned: [
        "Thanks for making the time today, Sam. We should talk about how Supperly is priced.",
        "Priya said the monthly plan is the one most people pick when they get to the end of the free week.",
    ])

    @Test(arguments: [
        ("They would pay $400.", "about four hundred dollars"), ("It costs $4,000 a month.", "four thousand a month"),
        ("The offer was $200k.", "two hundred thousand"), ("The offer was 200,000.", "it's 200k"),
        ("Starts March 15.".replacing("March", with: "on the"), "the fifteenth works"), ("Due in 2026.", "twenty twenty six"),
        ("Raised 1,500 dollars.", "fifteen hundred"), ("Grew 25%.", "twenty-five percent"), ("Costs $7.50.", "it is 7.50"),
        ("Cooks five nights a week.", "most nights"), ("The other two were students.", "students and people with limits"),
        ("Cooks about twelve nights.", "12 nights"), ("One hundred and five people came.", "there were 105"),
        ("Meets at 7:30.", "seven thirty"),
    ])
    func numbersMatchHoweverTheyAreSaid(claim: String, source: String) {
        #expect(check.isSupported(claim, by: [source]))
    }

    @Test(arguments: [
        ("They would pay $400.", "about forty dollars"), ("Cooks twelve nights a week.", "five nights a week"),
        ("They agreed on $4,000 a month.", "can you hear me all right?"), ("The offer was $300k.", "two hundred thousand"),
    ])
    func numbersNobodySaidAreFound(claim: String, source: String) {
        #expect(!check.isSupported(claim, by: [source]))
    }

    @Test(arguments: ["Asked Sam about pricing.", "Said Supperly's plan was fine. Then they stopped.", "The PM wants an API.", "He thinks I'm right.",
        "Sam explained the plan.", "Priya’s plan won. Will send it later.", "Mark it as done.", "Pricing came first.",
    ])
    func namesFromTheMeetingAreFine(claim: String) { #expect(check.isSupported(claim, by: [])) }

    @Test(arguments: ["The offer from Acme was rejected.", "Then Dana Whitfield joined.", "Asked Sam Whitfield.",
        "Dana explained the five kinds.", "They stopped. Lenny said to start small.",
    ])
    func namesNobodyMentionedAreFound(claim: String) { #expect(!check.isSupported(claim, by: [])) }

    @Test func otherLanguagesAreNotJudgedByEnglishRules() {
        let german = ClaimCheck(mentioned: ["Wir haben gestern lange über die Preise gesprochen und wollen nächste Woche entscheiden."])
        #expect(german.isSupported("Die Entscheidung über den Monatspreis fällt später.", by: []))
    }
}
