import AppKit
import GoatolaCalendar
import GoatolaKit
import Observation

/// Where the Google Calendar connection stands, for Settings and calendar setup.
@MainActor @Observable
final class CalendarConnection {
    enum Work: Equatable { case saving, connecting, disconnecting }

    private(set) var access: CalendarAccess?
    private(set) var calendars: [WatchedCalendar] = []
    private(set) var problem: String?
    private(set) var work: Work?

    @ObservationIgnored var onChange: () -> Void = {}

    private let signIn: GoogleSignIn
    private let reader: any CalendarReader
    private var connecting: Task<Void, Never>?

    init(signIn: GoogleSignIn, reader: any CalendarReader) {
        self.signIn = signIn
        self.reader = reader
    }

    func refresh() async {
        guard work == nil else { return }
        await attempt { try await update() }
    }

    /// Returns true when the client was saved, so the form can clear what was typed.
    func save(id: String, secret: String) async -> Bool {
        await run(.saving) {
            try await signIn.setClient(id: id, secret: secret)
            try await update()
        }
    }

    func connect() {
        connecting = Task {
            await run(.connecting) {
                _ = try await reader.requestAccess()
                NSApp.activate()
                try await update()
            }
        }
    }

    func cancelConnecting() { connecting?.cancel() }

    func disconnect() async {
        await run(.disconnecting) {
            let wasTold = try await signIn.disconnect()
            try await update()
            if !wasTold {
                problem =
                    "Goatola is signed out on this Mac, but Google could not be told. You can remove Goatola in your Google Account too."
            }
        }
    }

    func removeClient() async {
        await run(.disconnecting) {
            try await signIn.removeClient()
            try await update()
        }
    }

    private func update() async throws {
        calendars = []
        access = await reader.access()
        guard access == .allowed else { return }
        do {
            calendars = try await reader.calendars()
        } catch {
            // Reading is what shows that Google ended the sign-in.
            access = await reader.access()
            throw error
        }
    }

    @discardableResult
    private func run(_ kind: Work, _ action: () async throws -> Void) async -> Bool {
        guard work == nil else { return false }
        work = kind
        defer {
            work = nil
            onChange()
        }
        return await attempt(action)
    }

    @discardableResult
    private func attempt(_ action: () async throws -> Void) async -> Bool {
        problem = nil
        do {
            try await action()
            return true
        } catch is CancellationError {
            return false
        } catch {
            problem = error.localizedDescription
            return false
        }
    }
}
