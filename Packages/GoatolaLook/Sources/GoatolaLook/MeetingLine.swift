import GoatolaKit
import SwiftUI

/// A meeting in a list: its horn, its title and one sentence about it.
public struct MeetingLine: View {
    public enum Layout: Sendable, Hashable {
        /// Today and Library.
        case page
        /// The menu bar popover.
        case popover
    }

    private let row: MeetingRow
    private let layout: Layout
    private let now: Date
    private let action: () -> Void
    @State private var isHovering = false

    public init(_ row: MeetingRow, layout: Layout = .page, now: Date = .now, action: @escaping () -> Void) {
        self.row = row
        self.layout = layout
        self.now = now
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            content.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(spokenLabel)
        .accessibilityAction(.default, action)
    }

    @ViewBuilder private var content: some View {
        switch layout {
        case .page:
            HStack(spacing: 20) {
                Horn(segments: row.segments, size: .small).frame(width: 52, height: 52)
                TwoTone.text(row.meeting.title, row.summary, isFactGray: isHovering)
                    .textStyle(.row)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(day)
                    .textStyle(.detail)
                    .foregroundStyle(.look(.gray))
            }
            .padding(.vertical, 9)
        case .popover:
            HStack(spacing: 14) {
                Horn(segments: row.segments, size: .small).frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: row.meeting.title)
                        .textStyle(.popoverRow)
                        .foregroundStyle(.look(isHovering ? .gray : .ink))
                    Text(dayAndLength)
                        .textStyle(.popoverDetail)
                        .foregroundStyle(.look(.gray))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 8)
        }
    }

    private var day: String { LookFormat.day(row.meeting.startedAt, now: now) }

    private var dayAndLength: String {
        guard let endedAt = row.meeting.endedAt else { return day }
        let minutes = max(1, Int((endedAt.timeIntervalSince(row.meeting.startedAt) / 60).rounded()))
        return "\(day), \(LookFormat.length(minutes: minutes))"
    }

    private var spokenLabel: String {
        [LookFormat.ended(row.meeting.title), row.summary.map(LookFormat.ended), dayAndLength]
            .compactMap(\.self).joined(separator: " ")
    }
}
