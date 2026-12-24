import Foundation

/// An invented 52 minute mock interview. Jared is the interviewer, so `mic` asks and `system` answers.
enum SampleTranscript {
    static let durationMs = 52 * 60_000

    /// Start time in seconds, who spoke and what was heard.
    static let lines: [(Int, AudioSource, String)] = [
        (4, .mic, "Hey, good to see you. Can you hear me all right?"),
        (12, .system, "Loud and clear. Thanks for doing this."),
        (22, .mic, "Of course. Let's start with a quick introduction, then we'll go into the case."),
        (34, .system, "Sure. I spent two years running support for a scheduling tool, and I kept a list of what people asked for."),
        (62, .system, "Over time I cared more about which requests to build than how to answer them. That's what pulled me toward product."),
        (88, .system, "So I moved over to help with the roadmap last spring, and that's where I am now."),
        (104, .mic, "Great, that was clear and under two minutes. Ready for the case?"),
        (114, .system, "Yes, let's do it."),
        (122, .mic, "Here's the prompt. I'm sharing it on my screen. Design a product that helps people with something they do every week."),
        (150, .system, "Okay. Can I take a minute to think?"),
        (158, .mic, "Take your time."),
        (212, .system, "I'd like to pick something people do every week and mostly dislike, which is deciding what to cook."),
        (240, .system, "So my product is a meal planning app."),
        (252, .mic, "Meal planning, okay. Why that one?"),
        (262, .system, "It repeats every week, it takes real effort and most people start over each time."),
        (290, .mic, "Makes sense. Who is it for?"),
        (300, .system, "I see three segments. Busy parents, students and people with dietary limits."),
        (330, .system, "Students care most about cost, and they cook less often."),
        (352, .system, "People with dietary limits care about safety, so the stakes are higher but the group is smaller."),
        (384, .system, "Busy parents cook most nights and plan for other people, so the pain comes back every week."),
        (412, .mic, "Which one would you go with?"),
        (420, .system, "Busy parents. They feel it most often and they already pay for things that save time."),
        (448, .mic, "Okay. Tell me about one of them."),
        (458, .system, "Picture a parent with two kids who gets home at six. They have a full fridge and no plan."),
        (490, .system, "They end up making the same four dinners, and some of the food gets thrown out."),
        (520, .mic, "What's the hardest part of that evening?"),
        (530, .system, "The deciding. Cooking is fine once they know what it is."),
        (556, .mic, "So what would you build?"),
        (566, .system, "The first feature is a weekly plan that fills itself in from what you cooked before."),
        (598, .system, "You swipe away anything you don't want, and it finds a replacement."),
        (626, .mic, "How does it know what they cooked before?"),
        (636, .system, "At first it asks for five dinners the family already likes. After that it learns from what they keep."),
        (668, .system, "The second feature is a shopping list that groups things by store aisle."),
        (694, .mic, "Is the list more important than the plan?"),
        (704, .system, "No, the plan is the core. The list is what makes the plan useful on a Sunday."),
        (738, .mic, "Okay. Anything you'd want to ask me before you go further?"),
        (750, .system, "Actually, yes. What's the goal here? Are we trying to grow, or keep the people we have?"),
        (776, .mic, "Good question. Let's say it's a new product and we want people to stick with it."),
        (796, .system, "Then I should have asked that first. It makes the weekly plan matter more than the list."),
        (822, .mic, "Why is that?"),
        (830, .system, "The plan is the reason to come back each week. The list only helps if you're already there."),
        (862, .mic, "Let's look at the chart on my screen. It shows how often each group cooks."),
        (886, .system, "So parents cook about five nights a week, and students are closer to two."),
        (914, .system, "That supports going with parents, though it doesn't say how many of them plan ahead."),
        (944, .mic, "Fair. Assume about half of them do."),
        (958, .system, "Then I'd start with the half who already try to plan, since they've shown they want it."),
        (990, .mic, "How would you find out if that's right?"),
        (1_002, .system, "I'd talk to ten parents and ask them to show me last week's dinners."),
        (1_032, .system, "I'd also look at what they do now instead of asking what they wish they had."),
        (1_070, .mic, "What are people using today?"),
        (1_084, .system, "Mostly supper lee, but nobody opens it after wick two. I would score both ideas with rice first."),
        (1_094, .mic, "How would you price it?"),
        (1_101, .system, "I would start with a free tier. After that, a monthly price, but I would test a couple of options."),
        (1_115, .system, "The bigger question for me is whether they come back in week two"),
        (1_140, .mic, "Let's stay on that. Why week two?"),
        (1_152, .system, "The first week is new and fun. The second week is when it has to be easier than doing nothing."),
        (1_184, .mic, "What would you do about it?"),
        (1_194, .system, "I'd have next week's plan ready before they open the app, so they only have to say yes."),
        (1_226, .system, "A reminder on Saturday morning could work too, as long as it already has the plan in it."),
        (1_258, .mic, "What if they ignore the reminder?"),
        (1_268, .system, "Then I'd send fewer of them. If someone skips twice, I'd ask what got in the way."),
        (1_300, .mic, "Walk me through what you'd leave out of the first version."),
        (1_314, .system, "Grocery delivery, for one. It's a lot of work with partners before we know if the plan helps."),
        (1_350, .system, "I'd also leave out nutrition tracking. That's a different product."),
        (1_380, .mic, "Some people would say nutrition is why parents plan at all."),
        (1_394, .system, "They might be right. I'd check it in those ten conversations before I built anything for it."),
        (1_428, .mic, "Okay. What could go wrong with this idea?"),
        (1_442, .system, "The plan could be wrong in the first week, and they'd never trust it again."),
        (1_472, .system, "So I'd rather show three good dinners than seven average ones."),
        (1_504, .mic, "I like that. How would two parents use it together?"),
        (1_520, .system, "One plan with two phones. Either of them can swap a dinner, and the other one sees it."),
        (1_556, .mic, "What happens when they disagree?"),
        (1_568, .system, "The last change wins, and it shows who made it. I wouldn't build voting."),
        (1_600, .mic, "Good. Now compare it with a shared note or a spreadsheet."),
        (1_616, .system, "A note is free and everyone has one. It just doesn't suggest anything."),
        (1_648, .system, "So the suggestions have to be good enough to beat a blank page."),
        (1_680, .mic, "Which one is the bigger risk, the suggestions or the habit?"),
        (1_696, .system, "The habit. We can improve suggestions, but we can't make someone plan on a Sunday."),
        (1_732, .mic, "All right. Let's go back to pricing for a minute."),
        (1_746, .system, "Sure."),
        (1_754, .mic, "Here's a rough pricing page. What would you put in the free tier?"),
        (1_776, .system, "Parents could plan one full week without paying. That's enough to see if the dinners are any good."),
        (1_812, .mic, "And why a week and not a month?"),
        (1_824, .system, "By the second week they know if it helps. A free month only delays the answer."),
        (1_860, .mic, "I like the free tier. It fits the week two problem."),
        (1_884, .system, "Right, the limit and the habit line up."),
        (1_910, .mic, "Who would never pay for this?"),
        (1_924, .system, "Anyone who cooks twice a week. The free tier is probably all they need."),
        (1_958, .system, "I'm fine with that, since they may tell a friend who cooks every night."),
        (2_040, .mic, "And what would you charge after that?"),
        (2_047, .system, "Probably a monthly price. I would want to test a couple of options first."),
        (2_078, .mic, "Can you give me a number?"),
        (2_088, .system, "Not one I'd defend yet. I'd want to see what they pay for similar things."),
        (2_130, .mic, "Okay. We haven't talked about metrics. How would you know it's working?"),
        (2_152, .system, "The main one is how many families plan a second week."),
        (2_190, .system, "Then how many dinners they really cook out of the ones we planned."),
        (2_236, .mic, "What would worry you, even if those looked good?"),
        (2_254, .system, "If people kept the plan but still ordered out. I'd ask them each week for a while."),
        (2_330, .mic, "Let's stop there. How do you think it went?"),
        (2_352, .system, "I liked my structure. I think I got to the goal and the metrics too late."),
        (2_420, .mic, "I agree. The structure was strong. Next time, ask for the goal before you name a feature."),
        (2_510, .system, "That's fair. I'll put it at the top of my page."),
        (2_600, .mic, "And give one price with a reason. It's fine if it's wrong, as long as I can follow it."),
        (2_710, .system, "Got it. One number and why."),
        (2_820, .mic, "The free week was your best idea. Lead with that kind of thinking."),
        (2_930, .system, "Thank you. That helps a lot."),
        (3_020, .mic, "Same time next week? I'll bring a strategy case."),
        (3_070, .system, "Works for me. See you then."),
    ]

    static func segments(meetingID: String) -> [Segment] {
        lines.enumerated().map { index, line in
            let (second, source, text) = line
            let startMs = second * 1_000
            let nextStartMs = index + 1 < lines.count ? lines[index + 1].0 * 1_000 : durationMs
            let wordCount = text.split(separator: " ").count
            let endMs = min(nextStartMs - 400, startMs + max(2_500, wordCount * 1_100))
            // A repeating pattern that looks like speech and is the same on every run.
            let loudness = 0.05 + Double((index * 37) % 11) / 100
            return Segment(
                id: Int64(index + 1), meetingID: meetingID, source: source,
                startMs: startMs, endMs: endMs, text: text, rms: loudness)
        }
    }

    static func id(atSecond second: Int) -> Int64 {
        guard let index = lines.firstIndex(where: { $0.0 == second }) else {
            preconditionFailure("The sample has no line at \(second) seconds")
        }
        return Int64(index + 1)
    }
}
