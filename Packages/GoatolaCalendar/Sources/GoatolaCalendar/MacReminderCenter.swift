import Foundation
import UserNotifications

/// Shows reminders as macOS notifications with a Record button.
final class MacReminderCenter: NSObject, ReminderCenter, UNUserNotificationCenterDelegate {
    static let category = "goatola.meeting"
    static let recordAction = "goatola.record"

    private let taps: RecordTaps
    private var center: UNUserNotificationCenter { .current() }

    init(taps: RecordTaps) {
        self.taps = taps
        super.init()
        center.delegate = self
        center.setNotificationCategories([Self.meetingCategory])
    }

    static var meetingCategory: UNNotificationCategory {
        let record = UNNotificationAction(identifier: recordAction, title: "Record", options: [.foreground])
        return UNNotificationCategory(identifier: category, actions: [record], intentIdentifiers: [])
    }

    func allow() async throws -> Bool {
        let status = await center.notificationSettings().authorizationStatus
        guard status == .notDetermined else { return status != .denied }
        return try await center.requestAuthorization(options: [.alert, .sound])
    }

    func waiting() async -> [Reminder] {
        await center.pendingNotificationRequests().compactMap(Self.reminder)
    }

    func shown() async -> [Reminder] {
        await center.deliveredNotifications().compactMap { Self.reminder(from: $0.request) }
    }

    func add(_ reminder: Reminder) async throws {
        try await center.add(Self.request(for: reminder, now: Date()))
    }

    func removeWaiting(_ eventIDs: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: eventIDs.map(Self.identifier))
    }

    func removeShown(_ eventIDs: [String]) {
        center.removeDeliveredNotifications(withIdentifiers: eventIDs.map(Self.identifier))
    }

    // MARK: Requests

    private static func identifier(_ eventID: String) -> String { "goatola.meeting.\(eventID)" }

    static func request(for reminder: Reminder, now: Date) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        // A clock time stays true if the Mac was asleep and shows this late.
        content.body = "Starts at \(reminder.startsAt.formatted(date: .omitted, time: .shortened))."
        content.sound = .default
        content.categoryIdentifier = category
        // Two meetings at once stay apart, so each keeps its own Record button in view.
        content.threadIdentifier = reminder.eventID
        content.userInfo = [
            "event": reminder.eventID, "start": reminder.startsAt.timeIntervalSinceReferenceDate,
            "end": reminder.endsAt.timeIntervalSinceReferenceDate,
        ]
        return UNNotificationRequest(
            identifier: identifier(reminder.eventID), content: content, trigger: trigger(at: reminder.fireAt, now: now))
    }

    /// Nil shows the notification right away.
    private static func trigger(at date: Date, now: Date) -> UNNotificationTrigger? {
        guard date.timeIntervalSince(now) > 2 else { return nil }
        // Fixed to UTC so that travelling does not move the reminder.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let parts = calendar.dateComponents(
            [.calendar, .timeZone, .year, .month, .day, .hour, .minute, .second], from: date)
        return UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
    }

    static func reminder(from request: UNNotificationRequest) -> Reminder? {
        let info = request.content.userInfo
        guard let eventID = info["event"] as? String, let start = info["start"] as? Double,
            let end = info["end"] as? Double
        else { return nil }
        return Reminder(
            eventID: eventID, title: request.content.title, startsAt: Date(timeIntervalSinceReferenceDate: start),
            endsAt: Date(timeIntervalSinceReferenceDate: end))
    }

    /// Only the Record button counts. A click on the notification itself just opens the app.
    static func recordedEvent(action: String, request: UNNotificationRequest) -> String? {
        action == recordAction ? reminder(from: request)?.eventID : nil
    }

    // MARK: UNUserNotificationCenterDelegate

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if let eventID = Self.recordedEvent(
            action: response.actionIdentifier, request: response.notification.request) {
            taps.send(eventID)
        }
        completionHandler()
    }
}
