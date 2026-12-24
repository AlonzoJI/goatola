import Foundation
import GoatolaKit
import Testing

@testable import GoatolaNotes

@Suite struct WriterTests {
    private let address = URL(string: "http://localhost:1234/v1/")!

    private func writer(_ provider: ModelProvider, _ api: FakeAPI, keys: any KeyStore = testKeys) throws -> any NoteWriter {
        try #require(
            NoteWriters.writer(for: provider, keys: keys, compatibleAddress: address, transport: api.transport))
    }

    private func okFile(_ provider: ModelProvider) -> String {
        switch provider {
        case .openAI: "openai-ok.json"
        case .claude: "claude-ok.json"
        case .gemini: "gemini-ok.json"
        case .compatible: "compatible-ok.json"
        }
    }

    @Test(arguments: ModelProvider.allCases)
    func writesACheckedNote(provider: ModelProvider) async throws {
        let api = FakeAPI([.reply(200, try Fixture.envelope(okFile(provider), reply: "good.json"))])
        let note = try await writer(provider, api).write(request(), model: "some-model")
        #expect(note.blocks.map(\.text) == Sample.note.blocks.map(\.text))
        #expect(api.requests.count == 1)
        #expect(try api.body()["model"] as? String == "some-model")
    }

    @Test(arguments: ModelProvider.allCases, ["bad-dropped-line.json", "bad-reworded-line.json", "bad-invented-segment.json"])
    func retriesABadReplyOnce(provider: ModelProvider, bad: String) async throws {
        let badReply = FakeAPI.Answer.reply(200, try Fixture.envelope(okFile(provider), reply: bad))
        let recovers = FakeAPI([badReply, .reply(200, try Fixture.envelope(okFile(provider), reply: "good.json"))])
        _ = try await writer(provider, recovers).write(request(), model: "m")
        #expect(recovers.requests.count == 2)
        #expect(String(decoding: try #require(recovers.requests[1].httpBody), as: UTF8.self).contains("was rejected"))

        let fails = FakeAPI([badReply, badReply, badReply])
        await #expect { try await writer(provider, fails).write(request(), model: "m") } throws: { error in
            if case .badReply(let reason)? = error as? NoteWriterError { !reason.isEmpty } else { false }
        }
        #expect(fails.requests.count == 2)
    }

    @Test(arguments: [
        (ModelProvider.openAI, "openai-refusal.json", "declined"), (.openAI, "openai-incomplete.json", "cut short"),
        (.claude, "claude-refusal.json", "declined"), (.gemini, "gemini-incomplete.json", "cut short"),
    ])
    func refusedAndCutRepliesFail(provider: ModelProvider, file: String, reason: String) async throws {
        let answer = FakeAPI.Answer.reply(200, try Fixture.data(file))
        await #expect { try await writer(provider, FakeAPI([answer, answer])).write(request(), model: "m") } throws: {
            if case .badReply(let found)? = $0 as? NoteWriterError { found.contains(reason) } else { false }
        }
    }

    // MARK: Requests

    @Test func openAIRequestIsNotStored() async throws {
        let api = FakeAPI([.reply(200, try Fixture.envelope("openai-ok.json", reply: "good.json"))])
        _ = try await writer(.openAI, api).write(request(), model: NoteWriters.defaultModel)
        let sent = api.requests[0]
        #expect(sent.url?.absoluteString == "https://api.openai.com/v1/responses")
        #expect(sent.value(forHTTPHeaderField: "Authorization") == "Bearer test-openai")
        let body = try api.body()
        #expect(body["store"] as? Bool == false)
        #expect(body["model"] as? String == "gpt-6.2-sol")
        #expect(body.value(forKeyPath: "text.format.type") as? String == "json_schema")
        #expect(body.value(forKeyPath: "text.format.strict") as? Bool == true)
    }

    @Test func claudeAndGeminiRequestsUseTheirOwnShape() async throws {
        let claude = FakeAPI([.reply(200, try Fixture.envelope("claude-ok.json", reply: "good.json"))])
        _ = try await writer(.claude, claude).write(request(), model: "m")
        #expect(claude.requests[0].url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(claude.requests[0].value(forHTTPHeaderField: "x-api-key") == "test-claude")
        #expect(claude.requests[0].value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
        #expect(try claude.body().value(forKeyPath: "output_config.format.type") as? String == "json_schema")

        let gemini = FakeAPI([.reply(200, try Fixture.envelope("gemini-ok.json", reply: "good.json"))])
        _ = try await writer(.gemini, gemini).write(request(), model: "m")
        #expect(gemini.requests[0].url?.absoluteString == "https://generativelanguage.googleapis.com/v1beta/interactions")
        #expect(gemini.requests[0].value(forHTTPHeaderField: "x-goog-api-key") == "test-gemini")
        #expect(try gemini.body()["store"] as? Bool == false)
    }

    @Test func compatibleServerWithoutSchemasIsAskedAgain() async throws {
        let api = FakeAPI([
            .reply(400, Data()), .reply(200, try Fixture.envelope("compatible-ok.json", reply: "good.json")),
        ])
        _ = try await writer(.compatible, api).write(request(), model: "m")
        #expect(api.requests[1].url?.absoluteString == "http://localhost:1234/v1/chat/completions")
        #expect(api.requests[1].value(forHTTPHeaderField: "Authorization") == nil)
        #expect(try api.body(0)["response_format"] != nil)
        #expect(try api.body(1)["response_format"] == nil)
    }

    @Test(arguments: [
        ("http://localhost:1234", "http://localhost:1234/v1/models"),
        ("https://example.com/api/v1/chat/completions/", "https://example.com/api/v1/models"),
        ("https://example.com/openai", "https://example.com/openai/models"),
    ])
    func compatibleAddressIsTidied(address: String, expected: String) async throws {
        let api = FakeAPI([.reply(200, Data(#"{"data":[{"id":"llama-instruct"},{"id":"nomic-embed"}]}"#.utf8))])
        let writer = CompatibleWriter(address: try #require(URL(string: address)), keys: testKeys, transport: api.transport)
        #expect(try await writer.models().map(\.id) == ["llama-instruct"])
        #expect(api.requests[0].url?.absoluteString == expected)
    }

    @Test func savedPicturesAreSentAsImages() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        var request = request()
        request.screens[1].imagePath = try Sample.writePicture(.chart, to: folder)
        request.screens[2].imagePath = "/tmp/goatola-no-such-picture.png"
        for (provider, marker) in [(ModelProvider.openAI, "input_image"), (.claude, "media_type"), (.gemini, "mime_type\":\"image")] {
            let api = FakeAPI([.reply(200, try Fixture.envelope(okFile(provider), reply: "good.json"))])
            _ = try await writer(provider, api).write(request, model: "m")
            let body = String(decoding: try #require(api.requests[0].httpBody), as: UTF8.self).replacing("\\/", with: "/")
            #expect(body.components(separatedBy: marker).count == 2)
            #expect(body.contains("Screen [2]"))
        }
    }

    // MARK: Models

    @Test func modelListsLeaveOutOtherKinds() async throws {
        let openAI = FakeAPI([.reply(200, try Fixture.data("openai-models.json"))])
        #expect(
            try await writer(.openAI, openAI).models() == [
                ModelInfo(id: "gpt-6.2-sol", name: "6.2 Sol"),
                ModelInfo(id: "gpt-6.2-sol-2026-11-03", name: "gpt-6.2-sol-2026-11-03"),
                ModelInfo(id: "gpt-6-luna", name: "6 Luna"),
            ])
        let claude = FakeAPI([.reply(200, try Fixture.data("claude-models.json"))])
        #expect(try await writer(.claude, claude).models() == [ModelInfo(id: "claude-sonnet-5-6", name: "Claude Sonnet 5.6")])
        let gemini = FakeAPI([.reply(200, try Fixture.data("gemini-models.json"))])
        #expect(try await writer(.gemini, gemini).models() == [ModelInfo(id: "gemini-3.8-flash", name: "Gemini 3.8 Flash")])
        #expect(gemini.requests[0].url?.query()?.contains("key") == false)
    }

    // MARK: Errors

    @Test(arguments: [
        (401, #"{"error":{"code":"invalid_api_key"}}"#, NoteWriterError.refusedKey),
        (403, "", .refusedKey),
        (400, #"[{"error":{"code":400,"status":"INVALID_ARGUMENT","details":[{"reason":"API_KEY_INVALID"}]}}]"#, .refusedKey),
        (402, "", .noCredit),
        (429, #"{"error":{"type":"insufficient_quota","code":"credit_balance_exhausted"}}"#, .noCredit),
        (429, #"{"error":{"code":"project_spend_limit_exceeded"}}"#, .noCredit),
        (429, #"{"type":"error","error":{"type":"rate_limit_error","details":{"error_code":"enforced_spend_limit_reached"}}}"#, .noCredit),
        (400, #"{"error":{"type":"invalid_request_error","message":"You have reached your specified API usage limits."}}"#, .noCredit),
        (429, #"{"error":{"type":"rate_limit_error","code":"slow_down"}}"#, .rateLimited),
        (429, "not json", .rateLimited),
        (529, #"{"error":{"type":"overloaded_error"}}"#, .server(status: 529)),
        (404, #"{"error":{"code":"model_not_found"}}"#, .server(status: 404)),
    ])
    func statusesBecomeClearErrors(status: Int, body: String, expected: NoteWriterError) async throws {
        let api = FakeAPI([.reply(status, Data(body.utf8))])
        await #expect(throws: expected) { try await writer(.openAI, api).write(request(), model: "m") }
        #expect(api.requests.count == 1)
    }

    @Test(arguments: [URLError.Code.notConnectedToInternet, .cannotFindHost, .networkConnectionLost])
    func noNetworkIsOffline(code: URLError.Code) async throws {
        await #expect(throws: NoteWriterError.offline) {
            try await writer(.claude, FakeAPI([.failure(code)])).models()
        }
    }

    @Test func slowReplyIsTimedOut() async throws {
        await #expect(throws: NoteWriterError.timedOut) {
            try await writer(.openAI, FakeAPI([.failure(.timedOut)])).write(request(), model: "m")
        }
    }

    @Test func cancellingIsNotAnError() async throws {
        await #expect(throws: CancellationError.self) {
            try await writer(.openAI, FakeAPI([.failure(.cancelled)])).write(request(), model: "m")
        }
    }

    @Test(arguments: [ModelProvider.openAI, .claude, .gemini])
    func missingKeySendsNothing(provider: ModelProvider) async throws {
        let api = FakeAPI([])
        let writer = try writer(provider, api, keys: FakeKeyStore(keys: [provider: "  "]))
        await #expect(throws: NoteWriterError.missingKey) { try await writer.write(request(), model: "m") }
        await #expect(throws: NoteWriterError.missingKey) { try await writer.models() }
        #expect(api.requests.isEmpty)
    }
}
