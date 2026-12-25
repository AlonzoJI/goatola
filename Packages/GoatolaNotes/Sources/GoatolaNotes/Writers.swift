import Foundation
import GoatolaKit

/// The models the spec picks, and one place to make a writer for any provider.
public enum NoteWriters {
    public static let defaultProvider = ModelProvider.openAI
    /// For finished notes and Ask.
    public static let defaultModel = "gpt-6.2-sol"
    /// Cheaper, for transcript corrections.
    public static let correctionModel = "gpt-6-luna"

    /// Returns nil only for `.compatible` without an address.
    public static func writer(
        for provider: ModelProvider, keys: any KeyStore, compatibleAddress: URL? = nil,
        transport: HTTPTransport = .live
    ) -> (any NoteWriter)? {
        switch provider {
        case .openAI: OpenAIWriter(keys: keys, transport: transport)
        case .claude: ClaudeWriter(keys: keys, transport: transport)
        case .gemini: GeminiWriter(keys: keys, transport: transport)
        case .compatible: compatibleAddress.map { CompatibleWriter(address: $0, keys: keys, transport: transport) }
        }
    }
}

/// Room for the note and for the model's thinking, which counts toward the same limit.
private let maxOutputTokens = 16_000

/// Asks, checks the reply and asks once more if it broke a rule.
/// The second time, words without support are left out so the rest of the note is not lost with them.
private func checkedNote(
    for request: NoteRequest, ask: (NotePrompt) async throws -> String
) async throws -> NoteDocument {
    guard !request.raw.wordedLines.isEmpty || !request.segments.isEmpty || !request.screens.isEmpty else {
        return NoteDocument(summary: "", blocks: [])
    }
    var problem: ReplyProblem?
    for isLast in [false, true] {
        do {
            let reply = try await ask(NotePrompt(request, problem: problem))
            return try NoteReply(text: reply).document(for: request, dropsUnsupported: isLast)
        } catch let found as ReplyProblem {
            problem = found
        }
    }
    throw NoteWriterError.badReply(reason: problem?.reason ?? "")
}

private func decode<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
    guard let value = try? JSONDecoder().decode(type, from: data) else {
        throw ReplyProblem("The provider sent something Goatola could not read.")
    }
    return value
}

/// Runs a model list request, where there is nothing to retry.
private func listing(_ load: () async throws -> [ModelInfo]) async throws -> [ModelInfo] {
    do { return try await load() } catch let problem as ReplyProblem {
        throw NoteWriterError.badReply(reason: problem.reason)
    }
}

private let refused = ReplyProblem("The model declined to write this note.")
private let cutShort = ReplyProblem("The reply was cut short. Keep it brief.")
private let empty = ReplyProblem("The reply was empty.")

/// Providers list models for pictures, speech and search beside the ones that can write a note.
private func writesText(_ id: String) -> Bool {
    let others = [
        "embed", "whisper", "tts", "dall-e", "image", "sora", "moderation", "realtime", "audio", "transcribe",
        "babbage", "davinci", "instruct", "live", "lyria", "veo", "imagen", "robotics", "omni-", "aqa",
        "computer-use", "deep-research",
    ]
    return !others.contains { id.lowercased().contains($0) }
}

// MARK: OpenAI

/// https://developers.openai.com/api/reference/resources/responses/methods/create
public struct OpenAIWriter: NoteWriter {
    public let provider = ModelProvider.openAI
    private let keys: any KeyStore
    private let transport: HTTPTransport
    private let base = URL(string: "https://api.openai.com/v1")!

    public init(keys: any KeyStore, transport: HTTPTransport = .live) {
        self.keys = keys
        self.transport = transport
    }

    private var headers: [String: String] {
        get throws { ["Authorization": "Bearer \(try keys.requiredKey(for: .openAI))"] }
    }

    public func models() async throws -> [ModelInfo] {
        try await listing {
            let request = try URLRequest.json(base.appending(path: "models"), headers: headers)
            return try decode(OpenAIModelList.self, from: try await transport.body(for: request)).newestFirst
                .filter { writesText($0.id) }
        }
    }

    public func write(_ request: NoteRequest, model: String) async throws -> NoteDocument {
        let headers = try headers
        return try await checkedNote(for: request) { prompt in
            var content: [[String: Any]] = [["type": "input_text", "text": prompt.input]]
            for image in prompt.images {
                content.append(["type": "input_text", "text": image.caption])
                content.append([
                    "type": "input_image", "detail": "auto",
                    "image_url": "data:image/jpeg;base64,\(image.jpeg.base64EncodedString())",
                ])
            }
            let body: [String: Any] = [
                "model": model, "store": false, "instructions": prompt.instructions,
                "input": [["role": "user", "content": content]], "max_output_tokens": maxOutputTokens,
                "text": [
                    "format": [
                        "type": "json_schema", "name": "meeting_note", "strict": true, "schema": NoteReply.schema,
                    ]
                ],
            ]
            let data = try await transport.body(
                for: .json(base.appending(path: "responses"), headers: headers, body: body))
            return try decode(Reply.self, from: data).text
        }
    }

    private struct Reply: Decodable {
        struct Item: Decodable {
            struct Part: Decodable {
                var type: String
                var text: String?
            }
            var type: String
            var content: [Part]?
        }
        struct Failure: Decodable { var code: String? }
        struct Incomplete: Decodable { var reason: String? }

        var status: String?
        var error: Failure?
        var incomplete_details: Incomplete?
        var output: [Item]?

        var text: String {
            get throws {
                if let error {
                    if error.code == "rate_limit_exceeded" { throw NoteWriterError.rateLimited }
                    throw NoteWriterError.server(status: 500)
                }
                if status == "incomplete" {
                    throw incomplete_details?.reason == "content_filter" ? refused : cutShort
                }
                // Items can include reasoning, so only messages count.
                let parts = (output ?? []).filter { $0.type == "message" }.flatMap { $0.content ?? [] }
                if parts.contains(where: { $0.type == "refusal" }) { throw refused }
                guard let text = parts.last(where: { $0.type == "output_text" })?.text else { throw empty }
                return text
            }
        }
    }
}

private struct OpenAIModelList: Decodable {
    struct Model: Decodable {
        var id: String
        var created: Int?
    }
    var data: [Model]

    var newestFirst: [ModelInfo] {
        data.sorted { ($0.created ?? 0, $1.id) > ($1.created ?? 0, $0.id) }
            .map { ModelInfo(id: $0.id, name: Self.name(for: $0.id)) }
    }

    /// The list has no display names, so `gpt-6.2-sol` becomes `6.2 Sol`. Dated and other names stay as they are.
    private static func name(for id: String) -> String {
        guard id.hasPrefix("gpt-"), id.firstMatch(of: /-\d{4}/) == nil else { return id }
        return id.dropFirst(4).split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }
}

// MARK: Claude

/// https://platform.claude.com/docs/en/build-with-claude/structured-outputs
public struct ClaudeWriter: NoteWriter {
    public let provider = ModelProvider.claude
    private let keys: any KeyStore
    private let transport: HTTPTransport
    private let base = URL(string: "https://api.anthropic.com/v1")!

    public init(keys: any KeyStore, transport: HTTPTransport = .live) {
        self.keys = keys
        self.transport = transport
    }

    private var headers: [String: String] {
        get throws { ["x-api-key": try keys.requiredKey(for: .claude), "anthropic-version": "2026-10-21"] }
    }

    public func models() async throws -> [ModelInfo] {
        struct Page: Decodable {
            struct Model: Decodable {
                var id: String
                var display_name: String?
            }
            var data: [Model]
        }
        return try await listing {
            // 1,000 is the largest page, far more than there are models.
            let url = base.appending(path: "models").appending(queryItems: [URLQueryItem(name: "limit", value: "1000")])
            let data = try await transport.body(for: .json(url, headers: headers))
            return try decode(Page.self, from: data).data.map { ModelInfo(id: $0.id, name: $0.display_name ?? $0.id) }
        }
    }

    public func write(_ request: NoteRequest, model: String) async throws -> NoteDocument {
        let headers = try headers
        return try await checkedNote(for: request) { prompt in
            var content: [[String: Any]] = []
            for image in prompt.images {
                content.append(["type": "text", "text": image.caption])
                content.append([
                    "type": "image",
                    "source": [
                        "type": "base64", "media_type": "image/jpeg", "data": image.jpeg.base64EncodedString(),
                    ],
                ])
            }
            content.append(["type": "text", "text": prompt.input])
            // Thinking and effort stay at each model's default, since older models refuse the newer settings.
            let body: [String: Any] = [
                "model": model, "max_tokens": maxOutputTokens, "system": prompt.instructions,
                "messages": [["role": "user", "content": content]],
                "output_config": ["format": ["type": "json_schema", "schema": NoteReply.schema]],
            ]
            let data = try await transport.body(
                for: .json(base.appending(path: "messages"), headers: headers, body: body))
            return try decode(Reply.self, from: data).text
        }
    }

    private struct Reply: Decodable {
        struct Block: Decodable {
            var type: String
            var text: String?
        }
        var stop_reason: String?
        var content: [Block]

        var text: String {
            get throws {
                switch stop_reason {
                case "refusal": throw refused
                case "max_tokens", "model_context_window_exceeded": throw cutShort
                case "schema_enforcement_failed": throw ReplyProblem("The reply was not JSON in the requested shape.")
                default: break
                }
                guard let text = content.last(where: { $0.type == "text" })?.text else { throw empty }
                return text
            }
        }
    }
}

// MARK: Gemini

/// https://aistudio.google.com/api-reference/interactions-api
public struct GeminiWriter: NoteWriter {
    public let provider = ModelProvider.gemini
    private let keys: any KeyStore
    private let transport: HTTPTransport
    private let base = URL(string: "https://generativelanguage.googleapis.com/v1beta")!

    public init(keys: any KeyStore, transport: HTTPTransport = .live) {
        self.keys = keys
        self.transport = transport
    }

    private var headers: [String: String] {
        get throws { ["x-goog-api-key": try keys.requiredKey(for: .gemini), "Api-Revision": "2026-05-20"] }
    }

    public func models() async throws -> [ModelInfo] {
        struct Page: Decodable {
            struct Model: Decodable {
                var name: String
                var displayName: String?
                var supportedGenerationMethods: [String]?
            }
            var models: [Model]?
        }
        return try await listing {
            let url = base.appending(path: "models").appending(queryItems: [URLQueryItem(name: "pageSize", value: "1000")])
            let data = try await transport.body(for: .json(url, headers: headers))
            return (try decode(Page.self, from: data).models ?? []).compactMap { model in
                let id = model.name.hasPrefix("models/") ? String(model.name.dropFirst(7)) : model.name
                guard model.supportedGenerationMethods?.contains("generateContent") != false, writesText(id) else {
                    return nil
                }
                return ModelInfo(id: id, name: model.displayName ?? id)
            }
        }
    }

    public func write(_ request: NoteRequest, model: String) async throws -> NoteDocument {
        let headers = try headers
        return try await checkedNote(for: request) { prompt in
            var input: [[String: Any]] = [["type": "text", "text": prompt.input]]
            for image in prompt.images {
                input.append(["type": "text", "text": image.caption])
                input.append(["type": "image", "mime_type": "image/jpeg", "data": image.jpeg.base64EncodedString()])
            }
            // Google keeps requests for 55 days unless store is false.
            let body: [String: Any] = [
                "model": model, "store": false, "system_instruction": prompt.instructions, "input": input,
                "generation_config": ["max_output_tokens": maxOutputTokens],
                "response_format": ["type": "text", "mime_type": "application/json", "schema": NoteReply.schema],
            ]
            let data = try await transport.body(
                for: .json(base.appending(path: "interactions"), headers: headers, body: body))
            return try decode(Reply.self, from: data).text
        }
    }

    private struct Reply: Decodable {
        struct Step: Decodable {
            struct Part: Decodable {
                var type: String
                var text: String?
            }
            var type: String
            var content: [Part]?
        }
        var status: String?
        var steps: [Step]?

        var text: String {
            get throws {
                switch status {
                case "incomplete", "requires_continuation": throw cutShort
                case "failed", "cancelled": throw refused
                default: break
                }
                let output = steps?.last { $0.type == "model_output" }?.content ?? []
                let text = output.filter { $0.type == "text" }.compactMap(\.text).joined()
                guard !text.isEmpty else { throw empty }
                return text
            }
        }
    }
}

// MARK: Any OpenAI-compatible address

/// Uses Chat Completions, which most hosts and local servers copy. Sends the text read from screens, not the pictures.
public struct CompatibleWriter: NoteWriter {
    public let provider = ModelProvider.compatible
    private let base: URL
    private let keys: any KeyStore
    private let transport: HTTPTransport

    /// Takes an address such as `http://localhost:1234/v1`. The key is optional.
    public init(address: URL, keys: any KeyStore, transport: HTTPTransport = .live) {
        var path = address.path()
        for ending in ["/", "/chat/completions", "/"] where path.hasSuffix(ending) { path.removeLast(ending.count) }
        var parts = URLComponents(url: address, resolvingAgainstBaseURL: false)
        parts?.percentEncodedPath = path.isEmpty ? "/v1" : path
        base = parts?.url ?? address
        self.keys = keys
        self.transport = transport
    }

    private var headers: [String: String] {
        get throws { try keys.trimmedKey(for: .compatible).map { ["Authorization": "Bearer \($0)"] } ?? [:] }
    }

    public func models() async throws -> [ModelInfo] {
        try await listing {
            let data = try await transport.body(for: .json(base.appending(path: "models"), headers: headers))
            return try decode(OpenAIModelList.self, from: data).data.map { ModelInfo(id: $0.id, name: $0.id) }
                .filter { !$0.id.lowercased().contains("embed") }
        }
    }

    public func write(_ request: NoteRequest, model: String) async throws -> NoteDocument {
        let headers = try headers
        let url = base.appending(path: "chat/completions")
        let schema = String(
            decoding: try JSONSerialization.data(withJSONObject: NoteReply.schema, options: [.sortedKeys]), as: UTF8.self)
        return try await checkedNote(for: request) { prompt in
            // Not every server enforces a schema, so the prompt spells it out too.
            let instructions = prompt.instructions + "\n\nReply with only one JSON object that fits this schema:\n\(schema)"
            var body: [String: Any] = [
                "model": model,
                "messages": [
                    ["role": "system", "content": instructions], ["role": "user", "content": prompt.input],
                ],
                "response_format": [
                    "type": "json_schema",
                    "json_schema": ["name": "meeting_note", "strict": true, "schema": NoteReply.schema],
                ],
            ]
            // Other hosts can refuse fields they do not know.
            if base.host() == "api.openai.com" { body["store"] = false }
            let data: Data
            do {
                data = try await transport.body(for: .json(url, headers: headers, body: body))
            } catch NoteWriterError.server(let status) where status == 400 || status == 422 {
                // Probably a server without schema support. The check still guards the note.
                body["response_format"] = nil
                data = try await transport.body(for: .json(url, headers: headers, body: body))
            }
            return try decode(Reply.self, from: data).text
        }
    }

    private struct Reply: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable {
                var content: String?
                var refusal: String?
            }
            var message: Message
            var finish_reason: String?
        }
        var choices: [Choice]

        var text: String {
            get throws {
                guard let choice = choices.first else { throw empty }
                if choice.message.refusal != nil || choice.finish_reason == "content_filter" { throw refused }
                if choice.finish_reason == "length" { throw cutShort }
                guard let content = choice.message.content, !content.isEmpty else { throw empty }
                // Local reasoning models can print their thinking first.
                return content.components(separatedBy: "</think>").last ?? content
            }
        }
    }
}
