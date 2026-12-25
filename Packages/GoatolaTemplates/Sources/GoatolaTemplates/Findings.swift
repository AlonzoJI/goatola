import GoatolaKit

/// One habit seen in enough notes.
struct Finding {
    enum Habit {
        case adds(title: String, position: Int)
        case cuts(sectionID: String, everyTime: Bool)
        case moves(sectionID: String, to: Int)
        case resizes(sectionID: String, NoteEdits.Resize)
        case persona(Phrase.Kind)
    }

    var habit: Habit
    var key: ChangeKey
    /// Newest first.
    var meetingIDs: [String]
    /// How many notes were looked at.
    var total: Int
    var part: MyPart?
    var needsPartNamed: Bool

    func joined(with other: Finding) -> Finding {
        var both = self
        if case .cuts(let id, let always) = habit, case .cuts(_, let alwaysToo) = other.habit {
            both.habit = .cuts(sectionID: id, everyTime: always && alwaysToo)
        }
        both.meetingIDs += other.meetingIDs
        both.total += other.total
        both.part = nil
        both.needsPartNamed = false
        return both
    }

    func change(in template: TemplateVersion) -> TemplateChange? {
        guard let edit = edit(in: template), let words = words(in: template) else { return nil }
        return TemplateChange(edit: edit, myPart: part, headline: words.headline, reason: words.reason)
    }

    /// The part to name in the template's own words, so what was learned from one never changes the other.
    private var namedPart: MyPart? { needsPartNamed ? part : nil }

    private func edit(in template: TemplateVersion) -> TemplateEdit? {
        func say(_ phrase: Phrase, in sectionID: String) -> TemplateEdit? {
            guard let index = template.index(of: sectionID) else { return nil }
            return .changeInstructions(
                sectionID: sectionID, text: phrase.added(to: template.sections[index].instructions))
        }
        switch habit {
        case .adds(let title, let position):
            let key = StructureWords.key(title).replacing(" ", with: "-")
            let id = template.index(of: key) == nil ? key : "\(key)-\(template.sections.count)"
            let instructions = namedPart.map { Phrase(kind: .only, part: $0).text } ?? ""
            return .addSection(TemplateSection(id: id, title: title, instructions: instructions), at: position)
        case .cuts(let id, let everyTime):
            guard everyTime else { return say(Phrase(kind: .whenDiscussed, part: namedPart), in: id) }
            guard let part = namedPart, let index = template.index(of: id),
                !Phrase(kind: .only, part: part).isIn(template.sections[index].instructions)
            else { return .dropSection(id: id) }
            return say(Phrase(kind: .only, part: part.other), in: id)
        case .moves(let id, let position):
            guard let part = namedPart else { return .moveSection(id: id, to: position) }
            guard let from = template.index(of: id) else { return nil }
            let target = template.sections[position].title
            return say(Phrase(kind: position < from ? .before(target) : .after(target), part: part), in: id)
        case .resizes(let id, let resize):
            return say(Phrase(kind: resize == .shorter ? .shorter : .longer, part: namedPart), in: id)
        case .persona(let kind): return .changePersona(Phrase(kind: kind, part: namedPart).added(to: template.persona))
        }
    }

    // MARK: Words

    private func words(in template: TemplateVersion) -> (headline: String, reason: String)? {
        func title(_ id: String) -> String? {
            template.index(of: id).map { template.sections[$0].title.insideASentence }
        }
        let notes = "\(meetingIDs.count) of your last \(total) \(part.map { "\($0.name) " } ?? "")notes"
        switch habit {
        case .adds(let title, _):
            let isPlural = title.isPlural
            return (
                "You keep adding \(title.withArticle).",
                "You typed \(isPlural ? "them" : "one") into \(notes), but the template doesn’t ask for \(isPlural ? "them" : "it")."
            )
        case .cuts(let id, let everyTime):
            guard let title = title(id) else { return nil }
            let was = title.isPlural ? "They were" : "It was"
            return everyTime
                ? ("You always delete \(title).", "\(was) cut from \(notes) and never kept.")
                : ("You often delete \(title).", "\(was) cut from \(notes).")
        case .moves(let id, let position):
            guard let from = template.index(of: id), let title = title(id) else { return nil }
            let isUp = position < from
            let other = template.sections[position].title.insideASentence
            return (
                "You keep moving \(title) \(isUp ? "up" : "down").",
                "You put \(title.isPlural ? "them" : "it") \(isUp ? "before" : "after") \(other) in \(notes)."
            )
        case .resizes(let id, let resize):
            guard let title = title(id) else { return nil }
            let it = title.isPlural ? "them" : "it"
            return resize == .shorter
                ? ("You keep trimming \(title).", "You made \(it) much shorter in \(notes).")
                : ("You keep adding to \(title).", "You made \(it) much longer in \(notes).")
        case .persona(let kind):
            switch kind {
            case .noteShorter: return ("You keep trimming these notes.", "You made the whole note much shorter in \(notes).")
            case .noteLonger: return ("You keep adding detail.", "You made the whole note much longer in \(notes).")
            case .direct: return ("You keep taking out words like maybe.", "You made the wording more direct in \(notes).")
            case .softer: return ("You keep adding words like maybe.", "You made the wording less certain in \(notes).")
            case .firstPerson: return ("You keep writing as yourself.", "You changed lines to say I in \(notes).")
            case .whenDiscussed, .shorter, .longer, .only, .before, .after: return nil
            }
        }
    }
}

extension String {
    /// Good enough for headings. The word before of, to or asked carries the plural in "Areas to improve".
    var isPlural: Bool {
        let words = lowercased().split(separator: " ")
        return [words.first, words.last].contains { word in
            word.map { $0.count > 3 && $0.hasSuffix("s") && !$0.hasSuffix("ss") && !$0.hasSuffix("sis") } ?? false
        }
    }

    /// Such as "a hire signal", "an opinion" or "strengths".
    var withArticle: String {
        let text = insideASentence
        let first = text.lowercased().split(separator: " ").first.map(String.init) ?? ""
        let bare: Set<String> = ["what", "how", "why", "who", "when", "where", "which", "tell", "about", "the", "my", "our"]
        let mass: Set<String> = [
            "feedback", "advice", "context", "homework", "work", "evidence", "growth", "leadership", "logistics",
            "teamwork", "pricing", "product sense", "strategy", "research", "background", "communication", "creativity",
        ]
        guard !text.isPlural, !bare.contains(first), !mass.contains(text.lowercased()) else { return text }
        return ("aeio".contains(text.lowercased().prefix(1)) ? "an " : "a ") + text
    }
}

/// Finds the habits in one group of notes.
struct Findings {
    let group: NoteShapeLearner.Group
    let template: TemplateVersion
    let refusals: Refusals

    init(_ group: NoteShapeLearner.Group, template: TemplateVersion, refusals: Refusals) {
        self.group = group
        self.template = template
        self.refusals = refusals
    }

    var all: [Finding] { added + cut + [moved].compactMap(\.self) + lengths + wording }

    private var namedPart: MyPart? { group.needsPartNamed ? group.part : nil }

    /// Nil unless enough notes agree, fewer than half as many do the opposite and it was never refused.
    private func finding(
        _ habit: Finding.Habit, _ key: ChangeKey, where shows: (NoteEdits) -> Bool,
        against: (NoteEdits) -> Bool = { _ in false }
    ) -> Finding? {
        let meetings = group.edits.filter(shows).map(\.meetingID)
        guard meetings.count >= NoteShapeLearner.enough, group.edits.count(where: against) * 2 < meetings.count,
            !refusals.covers(key, for: group.part)
        else { return nil }
        return Finding(
            habit: habit, key: key, meetingIDs: meetings, total: group.edits.count, part: group.part,
            needsPartNamed: group.needsPartNamed)
    }

    // MARK: Sections

    private var added: [Finding] {
        let known = Set(template.titles.map(StructureWords.key))
        let keys = Set(group.edits.flatMap(\.added.keys)).subtracting(known).subtracting([""]).sorted()
        return keys.compactMap { key in
            let titles = group.edits.compactMap { $0.added[key] }
            guard let title = mostCommon(titles.map(\.title)) else { return nil }
            return finding(
                .adds(title: title, position: position(after: titles.compactMap(\.after))), .add(key),
                where: { $0.added[key] != nil }, against: { $0.cut.contains(key) })
        }
    }

    /// Under the heading it usually follows, and never below next steps.
    private func position(after headings: [String]) -> Int {
        let end = template.nextStepsIndex ?? template.sections.count
        guard let above = mostCommon(headings), headings.count(where: { $0 == above }) * 2 > headings.count,
            let index = template.sections.firstIndex(where: { StructureWords.key($0.title) == above })
        else { return end }
        return min(index + 1, end)
    }

    private func mostCommon(_ values: [String]) -> String? {
        let counts = Dictionary(grouping: values, by: \.self).mapValues(\.count)
        return counts.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
    }

    private var cut: [Finding] {
        template.sections.compactMap { section in
            let key = StructureWords.key(section.title)
            let everyTime = group.edits.allSatisfy { !$0.written.contains(key) || $0.cut.contains(key) }
            // Already asked for only when discussed, so there is nothing left to say unless it always goes.
            if !everyTime, Phrase(kind: .whenDiscussed, part: namedPart).isIn(section.instructions) { return nil }
            return finding(.cuts(sectionID: section.id, everyTime: everyTime), .cut(sectionID: section.id)) {
                $0.cut.contains(key)
            }
        }
    }

    // MARK: Order

    /// The one move that most notes agree on.
    private var moved: Finding? {
        let sections = template.sections
        let keys = sections.map { StructureWords.key($0.title) }
        // The writer always puts next steps last, so moving anything past them would do nothing.
        let movable = sections.indices.filter { keys[$0] != NoteShape.nextSteps }
        var settled = refusals.pairs(for: group.part)
        for section in sections {
            for phrase in Phrase.all(titles: template.titles)
            where phrase.part == nil || phrase.part == namedPart {
                if phrase.isIn(section.instructions) { settled.formUnion(template.pairs(from: phrase, in: section.id)) }
            }
        }
        func asKeys(_ pair: SectionPair) -> NoteEdits.Pair? {
            guard let first = template.index(of: pair.first), let second = template.index(of: pair.second) else { return nil }
            return NoteEdits.Pair(first: keys[first], second: keys[second])
        }

        var best: (finding: Finding, score: [Int])?
        for from in movable {
            for to in movable where to != from {
                let id = sections[from].id
                let needed = template.pairs(moving: id, to: to)
                let pairs = needed.compactMap(asKeys)
                guard needed.isDisjoint(with: settled), pairs.count == needed.count,
                    pairs.allSatisfy({ $0.first != NoteShape.nextSteps && $0.second != NoteShape.nextSteps }),
                    let found = finding(
                        .moves(sectionID: id, to: to), .order(needed),
                        where: { note in
                            let both = pairs.filter { note.shared.contains($0.first) && note.shared.contains($0.second) }
                            return !both.isEmpty && both.allSatisfy(note.swapped.contains)
                        },
                        against: { note in pairs.contains { note.swapped.contains($0.reversed) } })
                else { continue }
                let seen = pairs.count { pair in
                    group.edits.count { $0.swapped.contains(pair) } >= NoteShapeLearner.enough
                }
                // Moving one up and moving its neighbor down come out the same, and up is easier to picture.
                let score = [found.meetingIDs.count, seen, seen - pairs.count, to < from ? 1 : 0]
                if let best, !best.score.lexicographicallyPrecedes(score) { continue }
                best = (found, score)
            }
        }
        return best?.finding
    }

    // MARK: Length and tone

    private var lengths: [Finding] {
        func whole(_ resize: NoteEdits.Resize, _ kind: Phrase.Kind) -> Finding? {
            guard !Phrase(kind: kind, part: namedPart).isIn(template.persona) else { return nil }
            return finding(
                .persona(kind), .say(kind, sectionID: nil), where: { $0.wholeNote == resize },
                against: { $0.wholeNote != nil && $0.wholeNote != resize })
        }
        func each(_ resize: NoteEdits.Resize, _ kind: Phrase.Kind) -> [Finding] {
            template.sections.compactMap { section in
                guard !Phrase(kind: kind, part: namedPart).isIn(section.instructions) else { return nil }
                let key = StructureWords.key(section.title)
                return finding(
                    .resizes(sectionID: section.id, resize), .say(kind, sectionID: section.id),
                    where: { $0.resized[key] == resize },
                    against: { $0.resized[key] != nil && $0.resized[key] != resize })
            }
        }
        func either(_ resize: NoteEdits.Resize, _ section: Phrase.Kind, _ note: Phrase.Kind) -> [Finding] {
            let sections = each(resize, section)
            // One long section can change the length of the whole note, so blame the section.
            if sections.count == 1 { return sections }
            return whole(resize, note).map { [$0] } ?? sections
        }
        return either(.shorter, .shorter, .noteShorter) + either(.longer, .longer, .noteLonger)
    }

    private var wording: [Finding] {
        func habit(_ wording: NoteEdits.Wording, _ kind: Phrase.Kind, opposite: NoteEdits.Wording? = nil) -> Finding? {
            guard !Phrase(kind: kind, part: namedPart).isIn(template.persona) else { return nil }
            return finding(
                .persona(kind), .say(kind, sectionID: nil), where: { $0.wording.contains(wording) },
                against: { note in opposite.map(note.wording.contains) ?? false })
        }
        return [
            habit(.direct, .direct, opposite: .softer), habit(.softer, .softer, opposite: .direct),
            habit(.firstPerson, .firstPerson),
        ].compactMap(\.self)
    }
}
