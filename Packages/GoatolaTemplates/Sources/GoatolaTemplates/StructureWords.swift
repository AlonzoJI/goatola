import Foundation

/// The only headings Goatola may carry from a note into a template.
///
/// Spotting every name or private detail is guesswork, so this works the other way around. A heading is learned only
/// when the whole of it is on this list. Checking word by word is not enough, because harmless words can add up to a
/// verdict such as "do not hire". Everything else stays behind, even a heading that shows up every time.
enum StructureWords {
    /// The heading as a template should say it, or nil when it is not on the list.
    static func title(from heading: String) -> String? {
        var heading = heading.trimmingCharacters(in: .whitespaces)
        if heading.hasSuffix(":") { heading.removeLast() }
        guard heading.unicodeScalars.allSatisfy({ plain.contains($0) }), approved.contains(key(heading)) else { return nil }
        let title = heading.lowercased().split(separator: " ").map { $0 == "i" ? "I" : String($0) }.joined(separator: " ")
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

    private static let plain = CharacterSet.letters.union(CharacterSet(charactersIn: " ,&/?-'’"))

    /// Each names a topic any meeting could have. Leave out anything that judges, names or describes someone.
    static let headings = """
        action items, actions, agenda, agreements, alternatives, announcements, answers, approach, areas to improve,
        areas for improvement, assessment, assignments, assumptions, background, behavioral, behavioral questions, blockers,
        brainstorm, budget, case, case prompt, challenges, changes, clarifying questions, closing, collaboration, comments,
        communication, competitors, concepts, concerns, conclusion, confidence, constraints, context, creativity, criteria,
        customers, data, deadlines, debrief, decisions, decisions made, definitions, delivery, demo, dependencies, design,
        details, discussion, estimates, evaluation, evidence, examples, execution, experience, experiments, facts, feature
        ideas, features, feedback, findings, follow up, follow-ups, for next time, formulas, framework, gaps, goals, grade,
        growth, guesstimate, highlights, hire signal, hiring signal, homework, how I answered, how I did, how it went,
        hypotheses, ideas, impact, improvements, insights, interview questions, introduction, intro, issues, key concepts, key
        decisions, key ideas, key points, key takeaways, key terms, leadership, learnings, lessons, lessons learned,
        logistics, main ideas, main points, market, materials, metrics, milestones, mistakes, motivation, next steps, notes,
        objections, objectives, observations, open issues, open questions, opinion, opportunities, options, outcomes,
        overall, overall impression, overview, owners, pacing, people, plan, planning, practice, preparation, presentation,
        pricing, priorities, prioritization, problem, problems, process, product, product design, product sense, progress,
        project, pros and cons, purpose, questions, questions asked, questions for me, questions for them, questions I asked,
        questions they asked, questions to ask, questions to look up, reading, reasoning, recap, recommendations, red flags,
        references, reflections, requests, requirements, research, resources, results, retrospective, review, risks, roadmap,
        role, scenario, schedule, scope, score, scores, scoring, situation, skills, solutions, sources, standout moments,
        status, status updates, story, strategy, strengths, strengths and weaknesses, structure, style, suggestions, summary,
        support, takeaways, tasks, team, teamwork, technical, tell me about yourself, terms, terms and frameworks, themes, things to improve, things
        to remember, things to try, timeline, to do, todo, tone, topics, topics covered, tradeoffs, trade-offs, trends, updates, user
        research, users, values, vision, vocabulary, weaknesses, what changed, what I learned, what to improve, what to send,
        what to work on, what we decided, what we discussed, what went well, what went wrong, where I got stuck, why this
        company, why this role, wrap-up
        """
        .split(separator: ",").map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    private static let approved = Set(headings.map(key))
}
