import Foundation
import GoatolaKit

enum LibraryWords {
    static func things(_ kind: MeetingKind?) -> String {
        switch kind {
        case nil: "meetings and videos"
        case .meetings: "meetings"
        case .videos: "videos"
        }
    }

    /// Such as "4 meetings and 1 video."
    static func count(_ rows: [MeetingRow]) -> String {
        let videos = rows.count { $0.video != nil }
        let meetings = rows.count - videos
        let parts = [
            meetings == 0 ? nil : meetings == 1 ? "1 meeting" : "\(meetings) meetings",
            videos == 0 ? nil : videos == 1 ? "1 video" : "\(videos) videos",
        ]
        return parts.compactMap(\.self).joined(separator: " and ") + "."
    }

    static func empty(_ kind: MeetingKind?, inFolder: Bool) -> String {
        if inFolder { return kind == nil ? "This folder is empty." : "There are no \(things(kind)) in this folder." }
        return switch kind {
        case nil: "Meetings you record and videos you add show up here."
        case .meetings: "Meetings you record show up here."
        case .videos: "Videos you add show up here."
        }
    }
}

extension MeetingRow {
    /// A video's line starts with its channel.
    var withChannel: MeetingRow {
        var row = withStatus
        guard let channel = video?.channel, !channel.isEmpty else { return row }
        let ended = channel.last.map { ".?!".contains($0) } == true ? channel : channel + "."
        row.summary = [ended, row.summary].compactMap(\.self).joined(separator: " ")
        return row
    }
}
