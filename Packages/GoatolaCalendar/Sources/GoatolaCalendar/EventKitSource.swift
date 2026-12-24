import AppKit
import EventKit
import GoatolaKit

/// Reads the Mac's calendar store.
///
/// One actor owns the one store. anarlog found that reading from several threads at once can make
/// EventKit return no calendars at all.
actor EventKitSource: CalendarSource {
    private let store = EKEventStore()
    private var couldRead = false

    func permission() -> CalendarPermission {
        let permission: CalendarPermission =
            switch EKEventStore.authorizationStatus(for: .event) {
            case .notDetermined: .notAsked
            case .fullAccess: .allowed
            default: .denied
            }
        // A store made before Jared said yes stays empty until it is reset.
        if permission == .allowed, !couldRead { store.reset() }
        couldRead = permission == .allowed
        return permission
    }

    func requestPermission() async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            store.requestFullAccessToEvents { _, error in
                if let error { done.resume(throwing: error) } else { done.resume() }
            }
        }
    }

    func accounts() -> [CalendarAccount] {
        guard permission() == .allowed else { return [] }
        let calendars = store.calendars(for: .event).filter { $0.type != .birthday }
        return Dictionary(grouping: calendars) { $0.source?.sourceIdentifier ?? "" }.values.map { group in
            CalendarAccount(
                name: group[0].source?.title ?? "",
                kind: group[0].source?.sourceType == .calDAV ? .calDAV : .other,
                calendars: group.map { WatchedCalendar(id: $0.calendarIdentifier, name: $0.title) })
        }
    }

    func events(in dates: Range<Date>, calendarIDs: Set<String>) -> [SourceEvent] {
        guard permission() == .allowed else { return [] }
        let chosen = store.calendars(for: .event).filter { calendarIDs.contains($0.calendarIdentifier) }
        // EventKit treats an empty list as every calendar.
        guard !chosen.isEmpty else { return [] }
        let search = store.predicateForEvents(withStart: dates.lowerBound, end: dates.upperBound, calendars: chosen)
        return store.events(matching: search).compactMap(SourceEvent.init)
    }

    func changes() -> AsyncStream<Void> {
        refresh()
        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let center = NotificationCenter.default
            let tasks = [
                Self.listen(center, .EKEventStoreChanged) { continuation.yield() },
                Self.listen(center, .NSSystemTimeZoneDidChange) { continuation.yield() },
                // Jared may be coming back from System Settings, where permission and accounts change.
                Self.listen(center, NSApplication.didBecomeActiveNotification) { [weak self] in
                    await self?.refresh()
                    continuation.yield()
                },
            ]
            continuation.onTermination = { _ in tasks.forEach { $0.cancel() } }
        }
    }

    private static func listen(
        _ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping @Sendable () async -> Void
    ) -> Task<Void, Never> {
        let arrivals = AsyncStream<Void>(bufferingPolicy: .bufferingNewest(1)) { continuation in
            nonisolated(unsafe) let observer = center.addObserver(forName: name, object: nil, queue: nil) { _ in
                continuation.yield()
            }
            continuation.onTermination = { _ in center.removeObserver(observer) }
        }
        return Task { for await _ in arrivals { await action() } }
    }

    /// Asks macOS to fetch from Google now instead of at its next scheduled sync.
    private func refresh() {
        if permission() == .allowed { store.refreshSourcesIfNecessary() }
    }
}

extension SourceEvent {
    init?(_ event: EKEvent) {
        guard let start = event.startDate, let end = event.endDate, let calendar = event.calendar else { return nil }
        self.init(
            serverID: event.calendarItemExternalIdentifier ?? event.calendarItemIdentifier,
            calendarID: calendar.calendarIdentifier,
            title: event.title,
            startsAt: start,
            endsAt: end,
            isAllDay: event.isAllDay,
            isCancelled: event.status == .canceled,
            isRepeating: event.hasRecurrenceRules || event.isDetached,
            originalStart: event.occurrenceDate,
            organizer: event.organizer.map(Person.init),
            people: (event.attendees ?? []).map(Person.init))
    }
}

extension SourceEvent.Person {
    init(_ participant: EKParticipant) {
        self.init(
            name: participant.name,
            email: Self.email(from: participant.url),
            isMe: participant.isCurrentUser,
            hasDeclined: participant.participantStatus == .declined,
            isRoom: participant.participantType == .room || participant.participantType == .resource)
    }

    static func email(from url: URL) -> String? {
        guard url.scheme?.lowercased() == "mailto" else { return nil }
        let address = url.absoluteString.dropFirst("mailto:".count)
        return address.isEmpty ? nil : address.removingPercentEncoding ?? String(address)
    }
}
