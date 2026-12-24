#if DEBUG
import Foundation
import GoatolaCalendar
import GoatolaKit
import GoatolaStore
import Synchronization

extension Services {
    /// The sample meeting and made-up parts, for looking at screens. Nothing is recorded, sent or kept.
    /// Open the app with `--sample` to use it.
    static func sample() -> Services {
        let writer = FakeNoteWriter()
        return Services(
            store: FakeMeetingStore(), folder: StoreFolder(root: .temporaryDirectory.appending(path: "Goatola sample")),
            recorder: FakeMeetingRecorder(), watcher: FakeWindowWatcher(),
            calendar: FakeCalendarReader(events: Sample.events.map(\.movedToToday)),
            signIn: GoogleSignIn(secrets: SampleSecrets()), keys: FakeKeyStore(), exporter: FakeMarkdownExporter(),
            writer: { _, _ in writer })
    }
}

extension CalendarEvent {
    fileprivate var movedToToday: CalendarEvent {
        let calendar = Calendar.current
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: startsAt), to: calendar.startOfDay(for: .now)).day ?? 0
        var event = self
        event.startsAt = calendar.date(byAdding: .day, value: days, to: startsAt) ?? startsAt
        event.endsAt = calendar.date(byAdding: .day, value: days, to: endsAt) ?? endsAt
        return event
    }
}

private final class SampleSecrets: SecretStore {
    private let values = Mutex<[Secret: Data]>([:])
    func secret(_ name: Secret) -> Data? { values.withLock { $0[name] } }
    func setSecret(_ value: Data, for name: Secret) { values.withLock { $0[name] = value } }
    func removeSecret(_ name: Secret) { values.withLock { $0[name] = nil } }
}
#endif
