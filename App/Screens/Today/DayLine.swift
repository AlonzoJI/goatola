import GoatolaCalendar
import GoatolaKit
import GoatolaLook
import SwiftUI

/// The day from left to right, with a block for each event and a mark for now.
struct DayLine: View {
    let events: [CalendarEvent]
    let now: Date
    /// The event the sentence is about.
    let nextID: String?
    let recorded: Set<String>

    private static let blockHeight = 42.0

    var body: some View {
        let timed = events.filter { !$0.isAllDay }
        let allDay = events.filter(\.isAllDay)
        let span = DaySpan(timed, now: now)
        VStack(alignment: .leading, spacing: 10) {
            if !allDay.isEmpty {
                Text(verbatim: "All day: \(allDay.map(\.title).joined(separator: ", "))")
                    .textStyle(.event).foregroundStyle(.look(.gray)).lineLimit(2)
            }
            if !timed.isEmpty {
                blocks(timed, span)
                DayLabels {
                    ForEach(timed) { event in
                        label(event).layoutValue(key: DayLabels.Start.self, value: span.place(event.startsAt))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Your day")
    }

    private func blocks(_ events: [CalendarEvent], _ span: DaySpan) -> some View {
        GeometryReader { space in
            let width = space.size.width
            ZStack(alignment: .bottomLeading) {
                Rectangle().fill(.look(.dayLine)).frame(height: 2)
                ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                    let start = span.place(event.startsAt)
                    let overlaps = events[..<index].contains { $0.endsAt > event.startsAt }
                    UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4)
                        .fill(.look(color(event)))
                        .stroke(.look(.ground), lineWidth: overlaps ? 2 : 0)
                        .frame(
                            width: max(4, (span.place(event.endsAt) - start) * width),
                            height: overlaps ? Self.blockHeight * 0.6 : Self.blockHeight)
                        .offset(x: start * width)
                }
                if span.contains(now) {
                    Rectangle().fill(.look(.ink)).frame(width: 2, height: 56).offset(x: span.place(now) * width, y: 6)
                }
            }
            // The mark for now is taller than the line, and must not push it down.
            .frame(height: Self.blockHeight, alignment: .bottomLeading)
        }
        .frame(height: Self.blockHeight)
        .accessibilityHidden(true)
    }

    private func label(_ event: CalendarEvent) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: event.title).textStyle(.event.weight(.medium)).foregroundStyle(.look(.ink))
            Text(time(event)).textStyle(.event).foregroundStyle(.look(.gray))
        }
        .lineLimit(1)
        .help(event.title)
        .accessibilityElement(children: .combine)
    }

    private func time(_ event: CalendarEvent) -> String {
        if recorded.contains(event.id) { return "\(event.startsAt.clockTime), recorded" }
        return event.id == nextID ? "\(event.startsAt.clockTime) to \(event.endsAt.clockTime)" : event.startsAt.clockTime
    }

    private func color(_ event: CalendarEvent) -> Palette {
        if event.id == nextID { return .marigold }
        return recorded.contains(event.id) ? .ink : .dayLine
    }
}

/// The hours on the line. 9 to 6, or longer when the day is.
struct DaySpan {
    private let start: Date
    private let end: Date

    init(_ events: [CalendarEvent], now: Date, calendar: Calendar = .current) {
        let day = calendar.wholeDay(now)
        func at(_ hour: Int) -> Date { calendar.date(bySettingHour: hour, minute: 0, second: 0, of: now) ?? now }
        let first = events.map(\.startsAt).min().map { max($0, day.lowerBound) }
        let last = events.map(\.endsAt).max().map { min($0, day.upperBound) }
        let firstHour = first.flatMap { calendar.dateInterval(of: .hour, for: $0)?.start }
        let lastHour = last.flatMap { calendar.dateInterval(of: .hour, for: $0.addingTimeInterval(-1))?.end }
        start = min(at(9), firstHour ?? at(9))
        end = max(at(18), lastHour ?? at(18))
    }

    func contains(_ date: Date) -> Bool { date >= start && date <= end }

    /// 0 at the left end and 1 at the right.
    func place(_ date: Date) -> Double {
        min(1, max(0, date.timeIntervalSince(start) / end.timeIntervalSince(start)))
    }
}

/// Puts each label under the start of its block, and one line lower when it would run into another.
private struct DayLabels: Layout {
    struct Start: LayoutValueKey { static let defaultValue = 0.0 }

    private static let widest = 220.0
    private static let gap = 14.0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        return CGSize(width: width, height: frames(width, subviews).map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(bounds.width, subviews)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(_ width: CGFloat, _ subviews: Subviews) -> [CGRect] {
        var rowEnds: [CGFloat] = []
        return subviews.map { subview in
            let size = subview.sizeThatFits(ProposedViewSize(width: min(Self.widest, width), height: nil))
            let x = max(0, min(subview[Start.self] * width, width - size.width))
            let row = rowEnds.firstIndex { $0 + Self.gap <= x } ?? rowEnds.count
            if row == rowEnds.count { rowEnds.append(0) }
            rowEnds[row] = x + size.width
            return CGRect(origin: CGPoint(x: x, y: CGFloat(row) * (size.height + 6)), size: size)
        }
    }
}
