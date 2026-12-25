import Foundation
import GoatolaKit

/// Sends one request. Tests pass their own so nothing reaches a real API.
public struct AskTransport: Sendable {
    let send: @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    public init(send: @escaping @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)) {
        self.send = send
    }

    public static let live: AskTransport = {
        // Ephemeral, so no transcript or answer lands in a cache on disk.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
        return AskTransport { request in
            let (data, response) = try await session.data(for: request)
            guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            return (data, response)
        }
    }()

    /// Returns the JSON object in a successful reply, or throws a `NoteWriterError`.
    func post(_ url: URL, headers: [String: String], body: [String: Any]) async throws -> [String: Any] {
        var request = URLRequest(url: url, timeoutInterval: 180)
        request.httpMethod = "POST"
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Sorted, so the start of the request stays the same and providers can cache it.
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await send(request)
        } catch let error as URLError {
            switch error.code {
            case .cancelled: throw CancellationError()
            case .timedOut: throw NoteWriterError.timedOut
            default: throw NoteWriterError.offline
            }
        }
        guard (200..<300).contains(response.statusCode) else {
            throw APIFailure.error(status: response.statusCode, body: data)
        }
        guard let reply = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NoteWriterError.badReply(reason: "The provider sent something Goatola could not read.")
        }
        return reply
    }
}

/// A redirect could carry the key and the transcript to another host.
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? { nil }
}

/// Tells one cause from another. The same rules as `APIFailure` in GoatolaNotes, which is not public.
enum APIFailure {
    private static let noCredit: Set<String> = [
        "insufficient_quota", "credit_balance_exhausted", "organization_spend_limit_exceeded",
        "project_spend_limit_exceeded", "api_key_spend_limit_exceeded", "organization_usage_limit_exceeded",
        "billing_error", "enforced_spend_limit_reached", "contract_spend_limit_reached",
        "linked_organization_spend_limit_reached", "payment_required",
    ]

    static func error(status: Int, body: Data) -> NoteWriterError {
        let root = try? JSONSerialization.jsonObject(with: body)
        // Gemini sometimes wraps the error in an array.
        let object = root as? [String: Any] ?? (root as? [[String: Any]])?.first
        let error = object?["error"] as? [String: Any] ?? [:]
        let message = error["message"] as? String ?? ""
        let claude = error["details"] as? [String: Any]
        let google = error["details"] as? [[String: Any]] ?? []
        let found = [error["code"], error["type"], error["status"], claude?["error_code"]] + google.map { $0["reason"] }
        let codes = Set(found.compactMap { ($0 as? String)?.lowercased() })

        if status == 402 || !codes.isDisjoint(with: noCredit) { return .noCredit }
        if status == 401 || status == 403 || codes.contains("api_key_invalid") { return .refusedKey }
        if status == 429 { return .rateLimited }
        if status == 400 {
            // Claude sends a plain 400 for these, so its message is the only sign.
            if message.hasPrefix("You have reached your specified") || message.contains("credit balance is too low") {
                return .noCredit
            }
            if message.localizedCaseInsensitiveContains("web search is not enabled") {
                return .badReply(reason: "Web search is turned off for this account. Turn it on in the Claude Console.")
            }
        }
        return .server(status: status)
    }
}
