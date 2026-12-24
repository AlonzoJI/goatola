import Foundation
import GoatolaKit

/// Sends one request. Tests pass their own so nothing reaches a real API.
public struct HTTPTransport: Sendable {
    let send: @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    public init(send: @escaping @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)) {
        self.send = send
    }

    public static let live: HTTPTransport = {
        // Ephemeral, so no note or transcript lands in a cache on disk.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        // A model can think for minutes before its first byte.
        configuration.timeoutIntervalForRequest = 600
        let session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
        return HTTPTransport { request in
            let (data, response) = try await session.data(for: request)
            guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            return (data, response)
        }
    }()
}

/// A redirect could carry the key and the transcript to another host.
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? { nil }
}

extension HTTPTransport {
    /// Returns the body of a successful reply, or throws a `NoteWriterError`.
    func body(for request: URLRequest) async throws -> Data {
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await send(request)
        } catch let error as URLError {
            switch error.code {
            case .cancelled: throw CancellationError()
            case .timedOut: throw NoteWriterError.server(status: 408)
            default: throw NoteWriterError.offline
            }
        }
        guard (200..<300).contains(response.statusCode) else {
            throw APIFailure(status: response.statusCode, body: data).error
        }
        return data
    }
}

/// The parts of a provider's error body that tell one cause from another.
struct APIFailure {
    let status: Int
    private var codes: Set<String> = []
    private var message = ""

    init(status: Int, body: Data) {
        self.status = status
        let root = try? JSONSerialization.jsonObject(with: body)
        // Gemini sometimes wraps the error in an array.
        let object = root as? [String: Any] ?? (root as? [[String: Any]])?.first
        guard let error = object?["error"] as? [String: Any] else { return }
        message = error["message"] as? String ?? ""
        let claude = error["details"] as? [String: Any]
        let google = error["details"] as? [[String: Any]] ?? []
        let found = [error["code"], error["type"], error["status"], claude?["error_code"]] + google.map { $0["reason"] }
        codes = Set(found.compactMap { ($0 as? String)?.lowercased() })
    }

    private static let noCredit: Set<String> = [
        // OpenAI
        "insufficient_quota", "credit_balance_exhausted", "organization_spend_limit_exceeded",
        "project_spend_limit_exceeded", "api_key_spend_limit_exceeded", "organization_usage_limit_exceeded",
        // Claude
        "billing_error", "enforced_spend_limit_reached", "contract_spend_limit_reached",
        "linked_organization_spend_limit_reached",
        // Gemini
        "payment_required",
    ]

    var error: NoteWriterError {
        if status == 402 || !codes.isDisjoint(with: Self.noCredit) { return .noCredit }
        if status == 401 || status == 403 || codes.contains("api_key_invalid") { return .refusedKey }
        if status == 429 { return .rateLimited }
        // Claude sends a plain 400 for these two, so its message is the only sign.
        if status == 400,
            message.hasPrefix("You have reached your specified") || message.contains("credit balance is too low")
        {
            return .noCredit
        }
        return .server(status: status)
    }
}

extension URLRequest {
    static func json(_ url: URL, headers: [String: String], body: [String: Any]? = nil) throws -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 600)
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        }
        return request
    }
}

extension KeyStore {
    func requiredKey(for provider: ModelProvider) throws -> String {
        guard let key = try trimmedKey(for: provider) else { throw NoteWriterError.missingKey }
        return key
    }

    func trimmedKey(for provider: ModelProvider) throws -> String? {
        let key = try key(for: provider)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return key?.isEmpty == false ? key : nil
    }
}
