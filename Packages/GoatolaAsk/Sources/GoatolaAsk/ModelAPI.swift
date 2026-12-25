import Foundation
import GoatolaKit

/// Which model to use and how to reach it.
public struct AskModel: Sendable {
    let provider: ModelProvider
    let model: String
    let base: URL
    let keys: any KeyStore
    let transport: AskTransport

    /// Returns nil only for `.compatible` without an address.
    public init?(
        provider: ModelProvider, model: String, keys: any KeyStore, compatibleAddress: URL? = nil,
        transport: AskTransport = .live
    ) {
        switch provider {
        case .openAI: base = URL(string: "https://api.openai.com/v1")!
        case .claude: base = URL(string: "https://api.anthropic.com/v1")!
        case .gemini: base = URL(string: "https://generativelanguage.googleapis.com/v1beta")!
        case .compatible:
            guard let compatibleAddress else { return nil }
            base = Self.base(of: compatibleAddress)
        }
        self.provider = provider
        self.model = model
        self.keys = keys
        self.transport = transport
    }

    private static func base(of address: URL) -> URL {
        var path = address.path()
        for ending in ["/", "/chat/completions", "/"] where path.hasSuffix(ending) { path.removeLast(ending.count) }
        var parts = URLComponents(url: address, resolvingAgainstBaseURL: false)
        parts?.percentEncodedPath = path.isEmpty ? "/v1" : path
        return parts?.url ?? address
    }

    func headers() throws -> [String: String] {
        let saved = try keys.key(for: provider)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = saved?.isEmpty == false ? saved : nil
        if provider == .compatible { return key.map { ["Authorization": "Bearer \($0)"] } ?? [:] }
        guard let key else { throw NoteWriterError.missingKey }
        return switch provider {
        case .openAI, .compatible: ["Authorization": "Bearer \(key)"]
        case .claude: ["x-api-key": key, "anthropic-version": "2026-10-21"]
        case .gemini: ["x-goog-api-key": key, "Api-Revision": "2026-05-20"]
        }
    }
}

/// A question for the model about private things. Never has a web tool.
struct PrivatePrompt {
    var instructions: String
    /// The long part that stays the same between questions, so providers can cache it.
    var sources: String
    var request: String
    var replyName: String
    var schema: [String: Any]
}

/// Thinking counts toward this too.
let maxOutputTokens = 8_000

extension AskModel {
    /// Returns a reply in the prompt's shape. No request made here can reach the web.
    func reply<Reply: Decodable>(_ type: Reply.Type, to prompt: PrivatePrompt) async throws -> Reply {
        let text =
            switch provider {
            case .openAI: try await openAI(prompt)
            case .claude: try await claude(prompt)
            case .gemini: try await gemini(prompt)
            case .compatible: try await compatible(prompt)
            }
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end,
            let reply = try? JSONDecoder().decode(type, from: Data(text[start...end].utf8))
        else { throw NoteWriterError.badReply(reason: "The reply was not in the shape Goatola asked for.") }
        return reply
    }

    private func openAI(_ prompt: PrivatePrompt) async throws -> String {
        let reply = try await transport.post(
            base.appending(path: "responses"), headers: headers(),
            body: [
                "model": model, "store": false, "instructions": prompt.instructions,
                "input": prompt.sources + "\n\n" + prompt.request, "max_output_tokens": maxOutputTokens,
                "text": [
                    "format": [
                        "type": "json_schema", "name": prompt.replyName, "strict": true, "schema": prompt.schema,
                    ]
                ],
            ])
        return try OpenAIReply(reply).text
    }

    private func claude(_ prompt: PrivatePrompt) async throws -> String {
        let reply = try await transport.post(
            base.appending(path: "messages"), headers: headers(),
            body: [
                "model": model, "max_tokens": maxOutputTokens, "system": prompt.instructions,
                "messages": [
                    [
                        "role": "user",
                        "content": [
                            ["type": "text", "text": prompt.sources, "cache_control": ["type": "ephemeral"]],
                            ["type": "text", "text": prompt.request],
                        ],
                    ]
                ],
                "output_config": ["format": ["type": "json_schema", "schema": prompt.schema]],
            ])
        try ClaudeReply.check(reply)
        return ClaudeReply.blocks(reply).last { $0["type"] as? String == "text" }?["text"] as? String ?? ""
    }

    private func gemini(_ prompt: PrivatePrompt) async throws -> String {
        let reply = try await transport.post(
            base.appending(path: "interactions"), headers: headers(),
            body: [
                "model": model, "store": false, "system_instruction": prompt.instructions,
                "input": prompt.sources + "\n\n" + prompt.request,
                "generation_config": ["max_output_tokens": maxOutputTokens],
                "response_format": ["type": "text", "mime_type": "application/json", "schema": prompt.schema],
            ])
        return try GeminiReply(reply).text
    }

    /// Chat Completions, which most hosts and local servers copy.
    private func compatible(_ prompt: PrivatePrompt) async throws -> String {
        let schema = String(
            decoding: try JSONSerialization.data(withJSONObject: prompt.schema, options: [.sortedKeys]), as: UTF8.self)
        var body: [String: Any] = [
            "model": model,
            "messages": [
                [
                    "role": "system",
                    // Not every server enforces a schema, so the prompt spells it out too.
                    "content": prompt.instructions + "\n\nReply with only one JSON object that fits this schema:\n\(schema)",
                ],
                ["role": "user", "content": prompt.sources + "\n\n" + prompt.request],
            ],
            "response_format": [
                "type": "json_schema",
                "json_schema": ["name": prompt.replyName, "strict": true, "schema": prompt.schema],
            ],
        ]
        // Other hosts can refuse fields they do not know.
        if base.host() == "api.openai.com" { body["store"] = false }
        let url = base.appending(path: "chat/completions")
        let reply: [String: Any]
        do {
            reply = try await transport.post(url, headers: headers(), body: body)
        } catch NoteWriterError.server(let status) where status == 400 || status == 422 {
            body["response_format"] = nil
            reply = try await transport.post(url, headers: headers(), body: body)
        }
        let choice = (reply["choices"] as? [[String: Any]])?.first
        if choice?["finish_reason"] as? String == "length" { throw cutShort }
        let content = (choice?["message"] as? [String: Any])?["content"] as? String ?? ""
        // Local reasoning models can print their thinking first.
        return content.components(separatedBy: "</think>").last ?? content
    }
}

let cutShort = NoteWriterError.badReply(reason: "The reply was cut short.")
let declined = NoteWriterError.badReply(reason: "The model declined to answer.")

/// https://developers.openai.com/api/reference/resources/responses/methods/create
struct OpenAIReply {
    let text: String
    let annotations: [[String: Any]]

    init(_ reply: [String: Any]) throws {
        if let error = reply["error"] as? [String: Any] {
            if error["code"] as? String == "rate_limit_exceeded" { throw NoteWriterError.rateLimited }
            throw NoteWriterError.server(status: 500)
        }
        if reply["status"] as? String == "incomplete" {
            let reason = (reply["incomplete_details"] as? [String: Any])?["reason"] as? String
            throw reason == "content_filter" ? declined : cutShort
        }
        let parts = (reply["output"] as? [[String: Any]] ?? []).filter { $0["type"] as? String == "message" }
            .flatMap { $0["content"] as? [[String: Any]] ?? [] }
        if parts.contains(where: { $0["type"] as? String == "refusal" }) { throw declined }
        let last = parts.last { $0["type"] as? String == "output_text" }
        text = last?["text"] as? String ?? ""
        annotations = last?["annotations"] as? [[String: Any]] ?? []
    }
}

enum ClaudeReply {
    static func blocks(_ reply: [String: Any]) -> [[String: Any]] { reply["content"] as? [[String: Any]] ?? [] }

    static func check(_ reply: [String: Any]) throws {
        switch reply["stop_reason"] as? String {
        case "refusal": throw declined
        case "max_tokens", "model_context_window_exceeded": throw cutShort
        default: break
        }
    }
}

/// https://aistudio.google.com/docs/google-search
struct GeminiReply {
    let text: String
    let annotations: [[String: Any]]
    /// Google's own HTML. Its terms ask for it to be shown, unchanged, with the answer.
    let searchSuggestions: String?

    init(_ reply: [String: Any]) throws {
        switch reply["status"] as? String {
        case "incomplete", "requires_continuation": throw cutShort
        case "failed", "cancelled": throw declined
        default: break
        }
        let steps = reply["steps"] as? [[String: Any]] ?? []
        let output = (steps.last { $0["type"] as? String == "model_output" }?["content"] as? [[String: Any]] ?? [])
            .filter { $0["type"] as? String == "text" }
        text = output.compactMap { $0["text"] as? String }.joined()
        annotations = output.flatMap { $0["annotations"] as? [[String: Any]] ?? [] }
        let suggestions = steps.filter { $0["type"] as? String == "google_search_result" }
            .flatMap { $0["result"] as? [[String: Any]] ?? [] }
            .compactMap { $0["search_suggestions"] as? String }.filter { !$0.isEmpty }
        searchSuggestions = suggestions.isEmpty ? nil : suggestions.joined(separator: "\n")
    }
}
