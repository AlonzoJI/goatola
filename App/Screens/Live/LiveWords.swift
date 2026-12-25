import Foundation
import GoatolaKit

/// What the live screen says about the recording.
@MainActor
enum LiveWords {
    /// Started at 3:45 with one guest, using mock interview feedback.
    static func detail(of recording: Recording, templates: [Template]) -> String {
        var words = "Started at \(time(recording.meeting.startedAt))"
        if let guests = guests(recording.guests.count) { words += " with \(guests)" }
        if let template = templates.first(where: { $0.id == recording.template?.templateID }) {
            words += ", using \(insideASentence(template.name))"
        }
        return words + "."
    }

    static func otherSide(of recording: Recording) -> String {
        switch recording.guests.count {
        case 0: "Everyone else"
        case 1: "Your guest"
        default: "Your guests"
        }
    }

    /// Everything that is wrong right now, most serious first.
    static func problems(of recording: Recording) -> [String] {
        let problems = recording.problems
        let lost = recording.lostTracks
        var messages: [String] = []
        if problems.contains(.diskFull) {
            messages.append("This Mac is out of space, so new audio is not being saved. Free some space now.")
        } else if problems.contains(.saveFailed) {
            messages.append("Some of this meeting could not be saved yet. Goatola keeps trying.")
        }

        // Pausing already means nothing is recorded, so the tracks can wait until it goes on.
        if recording.isPaused {
            messages.append("Paused. Nothing is being recorded.")
            return messages
        }

        let isMicDenied = problems.contains(.micDenied)
        let isMicOut = isMicDenied || lost.contains(.mic)
        if isMicOut, lost.contains(.system) {
            messages.append("The mic and the call both stopped coming in. Nothing is being recorded, but Goatola keeps trying.")
        } else if isMicDenied {
            messages.append("Goatola can’t use the mic, so your side is not being recorded. Turn it on in System Settings.")
        } else if isMicOut {
            // A recording of only the mic never has a level for the call.
            messages.append(
                recording.levels[.system] == nil
                    ? "The mic stopped working. Goatola keeps trying."
                    : "The mic stopped working. The call is still recording and Goatola keeps trying.")
        } else if lost.contains(.system) {
            messages.append("The call’s sound stopped coming in. Your mic is still recording and Goatola keeps trying.")
        }

        if problems.contains(.systemAudioSilent) {
            messages.append("Goatola can’t hear the call. Turn on system audio recording for Goatola in System Settings.")
        }
        if problems.contains(.modelUnavailable) {
            messages.append("There is no live transcript because the speech model is not on this Mac. The transcript is written after you stop.")
        }
        return messages
    }

    /// The words being heard now, or the last ones that were.
    static func lastSaid(in recording: Recording) -> String? {
        latestDraft(in: recording)?.text ?? recording.segments.last?.bestText
    }

    static func talking(in recording: Recording) -> AudioSource? {
        recording.isPaused ? nil : latestDraft(in: recording)?.source
    }

    private static func latestDraft(in recording: Recording) -> HeardSegment? {
        recording.drafts.values.max { $0.endMs < $1.endMs }
    }

    /// 3:45, without AM or PM. Clocks set to 24 hours keep theirs.
    private static func time(_ date: Date) -> String {
        var time = date.formatted(date: .omitted, time: .shortened)
        for symbol in [Calendar.current.amSymbol, Calendar.current.pmSymbol] { time = time.replacing(symbol, with: "") }
        return time.trimmingCharacters(in: .whitespaces)
    }

    private static func guests(_ count: Int) -> String? {
        let words = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]
        guard count > 0 else { return nil }
        return "\(count <= words.count ? words[count - 1] : String(count)) \(count == 1 ? "guest" : "guests")"
    }

    /// Leaves names such as PM interview alone.
    private static func insideASentence(_ name: String) -> String {
        guard name.dropFirst().first?.isLowercase == true else { return name }
        return name.prefix(1).lowercased() + name.dropFirst()
    }
}
