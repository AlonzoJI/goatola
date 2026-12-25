import Foundation

/// The only words Goatola may carry from a note into a template.
///
/// Spotting every name or private detail is guesswork, so this works the other way around. A heading is learned
/// only when each word in it describes the shape of a note. Everything else stays behind, even a heading that
/// shows up every time.
enum StructureWords {
    static let mostWords = 6

    /// The heading as a template should say it, or nil when it holds any other word, a number or a quote.
    static func title(from heading: String) -> String? {
        var heading = heading.trimmingCharacters(in: .whitespaces)
        if heading.hasSuffix(":") { heading.removeLast() }
        guard heading.unicodeScalars.allSatisfy({ plain.contains($0) }) else { return nil }
        let words = heading.lowercased().replacing("’", with: "'").split(separator: " ").map(String.init)
        guard (1...mostWords).contains(words.count) else { return nil }
        let bare = words.map { $0.trimmingCharacters(in: punctuation) }
        guard bare.contains(where: subjects.contains),
            bare.allSatisfy({ $0.isEmpty || subjects.contains($0) || joiners.contains($0) })
        else { return nil }
        let title = words.map { $0 == "i" ? "I" : $0 }.joined(separator: " ")
        return title.prefix(1).uppercased() + title.dropFirst()
    }

    /// The same for "Hire signal", "hire signals" and "The hire signal:".
    static func key(_ heading: String) -> String {
        heading.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
            .replacing("’", with: "").replacing("'", with: "")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
            .filter { !["a", "an", "the", "my", "our"].contains($0) }
            .map { $0.count > 3 && $0.hasSuffix("s") && !$0.hasSuffix("ss") ? String($0.dropLast()) : $0 }
            .joined(separator: " ")
    }

    private static let punctuation = CharacterSet(charactersIn: ",&/?-")
    private static let plain = CharacterSet.letters.union(CharacterSet(charactersIn: " ,&/?-'’"))

    static let joiners = words(
        """
        a about after an and are as at be before by did do does during each every first for from had has how i in into
        is it last let's make me more most my need needs next not of on or other our over that the their them they this
        time to up us was we were what what's when where which who why with yourself myself
        """)

    /// Leave out any word that is also a common first name, such as mark, and any verdict, such as strong or failed.
    static let subjects = words(
        """
        action actions agenda agreed agreement alternatives analysis announcements answer answered answers approach
        area areas argument arguments ask asked asks assessment assignment assignments assumption assumptions
        background behavior behavioral blocker blockers brainstorm brainstorming budget candidate capabilities case
        cases change changed changes check checklist clarifying closing collaboration comments communication
        competitors concept concepts concern concerns conclusion confidence constraints context creativity criteria
        customer customers data date dates deadline deadlines debrief decided decision decisions definition definitions
        delivery demo dependencies design detail details did discussed discussion doubts due estimate estimation
        evaluation evidence example examples execution exercises experience experiments explanation fact facts feature
        features feedback finding findings fit follow follow-up follow-ups followup followups format formula formulas
        framework frameworks gap gaps goal goals grade grades growth guesstimate happened highlights hire hiring
        homework hypotheses hypothesis idea ideas impact improve improvement improvements insights instructions
        interview interviewer introduction introductions intro intros issue issues job key kickoff know leadership
        learn learned learning learnings lecture lesson lessons limits logistics logic look looking main market
        materials measure meeting method methods metric metrics milestones mistakes motivation notes observations
        objections objectives offer open opinion opportunities options order outcome outcomes overall overview owners
        pace pacing pain part people personas plan planning plans pointers points position practice preparation
        presentation pricing priorities prioritization problem problems process product progress project pronunciation
        pros cons prototype purpose question questions quiz reading readings reason reasoning reasons recap
        recommendation recommendations red flags references reflection reflections remember requests requirements
        research resources response responses result results retrospective review reviews risk risks role roadmap rubric
        scenario schedule scope score scores scoring section segments send sense setup signal signals situation skill
        skills solution solutions source sources standout start status step steps stop story stories strategy
        strength strengths structure study style subject success suggested suggestions summary support surprises tactics
        takeaway takeaways talked talking task tasks team teamwork technical tell term terms test theme themes theory
        timeline todo to-do to-dos tone topic topics trade-offs tradeoff tradeoffs trends updates user users values
        verdict vision vocabulary warmup watch weaknesses went work wrap-up
        """)

    private static func words(_ list: String) -> Set<String> { Set(list.split(whereSeparator: \.isWhitespace).map(String.init)) }
}
