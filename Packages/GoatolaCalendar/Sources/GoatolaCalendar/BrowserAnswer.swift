import Foundation
import Network

/// Waits on this Mac for the browser to come back from Google with a code.
///
/// It listens on 127.0.0.1 only, so no other computer can reach it, and it ignores any visit without the
/// `state` that this sign-in made up.
final class BrowserAnswer: Sendable {
    private static let longestRequest = 16_384

    private let listener: NWListener
    private let state: String
    private let answers: AsyncThrowingStream<String, any Error>
    private let answer: AsyncThrowingStream<String, any Error>.Continuation
    private let queue = DispatchQueue(label: "goatola.google-sign-in")

    init(state: String) throws {
        self.state = state
        let settings = NWParameters.tcp
        settings.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        listener = try NWListener(using: settings)
        (answers, answer) = AsyncThrowingStream.makeStream(of: String.self)
    }

    /// Returns the address Google sends the browser to.
    func start() async throws -> String {
        let (states, state) = AsyncStream.makeStream(of: NWListener.State.self)
        listener.stateUpdateHandler = { state.yield($0) }
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return connection.cancel() }
            connection.start(queue: self.queue)
            self.read(connection, Data())
        }
        listener.start(queue: queue)
        for await state in states {
            switch state {
            case .ready:
                guard let port = listener.port else { continue }
                return "http://127.0.0.1:\(port.rawValue)"
            case .failed(let error): throw error
            case .cancelled: throw CancellationError()
            default: continue
            }
        }
        throw CancellationError()
    }

    func code(within patience: Duration) async throws -> String {
        let limit = Task { [answer] in
            try await Task.sleep(for: patience)
            answer.finish(throwing: GoogleCalendarError.timedOut)
        }
        defer { limit.cancel() }
        for try await code in answers { return code }
        throw CancellationError()
    }

    func stop() {
        answer.finish()
        listener.cancel()
    }

    private func read(_ connection: NWConnection, _ earlier: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: Self.longestRequest) { [weak self] data, _, isDone, error in
            guard let self else { return connection.cancel() }
            let request = earlier + (data ?? Data())
            if request.contains(Data("\r\n\r\n".utf8)) {
                self.reply(to: String(decoding: request, as: UTF8.self), on: connection)
            } else if isDone || error != nil || request.count > Self.longestRequest {
                connection.cancel()
            } else {
                self.read(connection, request)
            }
        }
    }

    private func reply(to request: String, on connection: NWConnection) {
        let result = Self.result(of: request, state: state)
        let (status, words) =
            switch result {
            case .success: ("200 OK", "Almost done. Go back to Goatola. You can close this tab.")
            case .failure: ("200 OK", "Goatola was not connected. Go back to Goatola to try again. You can close this tab.")
            case nil: ("404 Not Found", "There is nothing here.")
            }
        let page = "<!doctype html><meta charset=\"utf-8\"><title>Goatola</title><p>\(words)</p>"
        let head = [
            "HTTP/1.1 \(status)", "Content-Type: text/html; charset=utf-8", "Content-Length: \(page.utf8.count)",
            "Cache-Control: no-store", "Referrer-Policy: no-referrer", "Connection: close",
        ]
        let reply = Data((head.joined(separator: "\r\n") + "\r\n\r\n" + page).utf8)
        connection.send(content: reply, completion: .contentProcessed { [answer] _ in
            connection.cancel()
            // Only now, because the answer closes the listener.
            switch result {
            case .success(let code): answer.yield(code)
            case .failure(let error): answer.finish(throwing: error)
            case nil: break
            }
        })
    }

    /// Nil for a visit that has nothing to do with this sign-in, such as the browser asking for an icon.
    static func result(of request: String, state: String) -> Result<String, GoogleCalendarError>? {
        let parts = request.prefix { !$0.isNewline }.split(separator: " ")
        guard parts.count == 3, parts[0] == "GET", let page = URLComponents(string: "http://127.0.0.1\(parts[1])") else {
            return nil
        }
        func value(_ name: String) -> String? { page.queryItems?.first { $0.name == name }?.value }
        guard page.path == "/" || page.path.isEmpty, value("state") == state else { return nil }
        if let code = value("code"), !code.isEmpty { return .success(code) }
        return value("error") == nil ? nil : .failure(.refused)
    }
}
