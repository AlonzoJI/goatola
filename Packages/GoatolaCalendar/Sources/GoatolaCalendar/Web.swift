import Foundation

/// Sends one request. Tests answer it themselves.
typealias Fetch = @Sendable (URLRequest) async throws -> (Data, Int)

enum Web {
    /// Keeps nothing on disk, because answers hold tokens and events.
    static let fetch: Fetch = {
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForRequest = 20
        settings.urlCache = nil
        let session = URLSession(configuration: settings)
        return { request in
            do {
                let (data, response) = try await session.data(for: request)
                return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
            } catch let error as URLError where error.code != .cancelled {
                throw GoogleCalendarError.offline
            }
        }
    }()

    /// Calendar IDs hold characters such as # and @, and URLComponents leaves some of them alone.
    static func encode(_ text: String) -> String {
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return text.addingPercentEncoding(withAllowedCharacters: plain) ?? ""
    }

    static func form(_ fields: KeyValuePairs<String, String>) -> String {
        fields.map { "\(encode($0.key))=\(encode($0.value))" }.joined(separator: "&")
    }
}
