import Foundation
import GoatolaKit
import Synchronization
import Testing

@testable import GoatolaAsk

/// Answers from a list and keeps every request. Nothing reaches the network.
final class FakeAPI: Sendable {
    enum Answer: Sendable {
        case reply(Int, String)
        case failure(URLError.Code)
    }

    private let state: Mutex<(answers: [Answer], requests: [URLRequest])>

    init(_ answers: Answer...) { state = Mutex((answers, [])) }

    var requests: [URLRequest] { state.withLock { $0.requests } }

    var transport: AskTransport {
        AskTransport { request in
            let answer = self.state.withLock { state in
                state.requests.append(request)
                return state.answers.isEmpty ? .failure(.badURL) : state.answers.removeFirst()
            }
            switch answer {
            case .reply(let status, let text):
                return (
                    Data(text.utf8),
                    HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
                )
            case .failure(let code): throw URLError(code)
            }
        }
    }

    func text(_ index: Int) throws -> String { String(decoding: try #require(requests[index].httpBody), as: UTF8.self) }

    func body(_ index: Int) throws -> NSDictionary {
        try #require(try JSONSerialization.jsonObject(with: Data(text(index).utf8)) as? NSDictionary)
    }

    func model(_ provider: ModelProvider) -> AskModel {
        AskModel(
            provider: provider, model: "test-model",
            keys: FakeKeyStore(keys: [.openAI: "test-openai\n", .claude: "test-claude", .gemini: "test-gemini"]),
            compatibleAddress: URL(string: "http://localhost:1234/v1/"), transport: transport)!
    }

    func agent(_ provider: ModelProvider) -> MeetingAskAgent {
        MeetingAskAgent(model: model(provider), ownerName: "Jared Example")
    }
}

/// The replies below follow the examples in each provider's docs.
enum Reply {
    static func json(_ value: Any) -> String {
        String(decoding: try! JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]), as: UTF8.self)
    }

    /// Wraps a private reply the way a provider sends it.
    static func structured(_ provider: ModelProvider, _ value: Any) -> FakeAPI.Answer {
        let text = json(value)
        let body: [String: Any] =
            switch provider {
            case .openAI:
                [
                    "status": "completed",
                    "output": [
                        ["type": "reasoning"],
                        ["type": "message", "content": [["type": "output_text", "text": text, "annotations": []]]],
                    ],
                ]
            case .claude: ["stop_reason": "end_turn", "content": [["type": "thinking"], ["type": "text", "text": text]]]
            case .gemini:
                ["status": "completed", "steps": [["type": "model_output", "content": [["type": "text", "text": text]]]]]
            case .compatible:
                ["choices": [["finish_reason": "stop", "message": ["content": "<think>{hm}</think>" + text]]]]
            }
        return .reply(200, json(body))
    }

    static func meeting(_ provider: ModelProvider, _ answer: String, _ sources: [(String, Int)]) -> FakeAPI.Answer {
        structured(
            provider,
            ["answered": true, "answer": answer, "sources": sources.map { ["kind": $0.0, "number": $0.1] as [String: Any] }])
    }

    static func notInMeeting(_ provider: ModelProvider) -> FakeAPI.Answer {
        structured(provider, ["answered": false, "answer": "", "sources": []])
    }

    static let page = "https://www.intercom.com/blog/rice"

    static func web(_ provider: ModelProvider, _ text: String, url: String = page) -> FakeAPI.Answer {
        let citation: [String: Any] = [
            "type": "url_citation", "url": url, "title": "RICE", "start_index": 0, "end_index": 5,
        ]
        let body: [String: Any] =
            switch provider {
            case .openAI:
                [
                    "status": "completed",
                    "output": [
                        ["type": "web_search_call", "status": "completed"],
                        ["type": "message", "content": [["type": "output_text", "text": text, "annotations": [citation]]]],
                    ],
                ]
            case .claude:
                [
                    "stop_reason": "end_turn",
                    "content": [
                        ["type": "text", "text": "I'll search for that."],
                        ["type": "server_tool_use", "id": "1", "name": "web_search"],
                        ["type": "web_search_tool_result", "tool_use_id": "1", "content": []],
                        ["type": "text", "text": text, "citations": [["type": "web_search_result_location", "url": url, "title": "RICE"]]],
                    ],
                ]
            case .gemini:
                [
                    "status": "completed",
                    "steps": [
                        ["type": "google_search_result", "result": [["search_suggestions": "<div>chips</div>"]]],
                        ["type": "model_output", "content": [["type": "text", "text": text, "annotations": [citation]]]],
                    ],
                ]
            case .compatible: [:]
            }
        return .reply(200, json(body))
    }
}

let webProviders = [ModelProvider.openAI, .claude, .gemini]

/// The live sample with a template that keeps Ask closed.
var realInterview: MeetingDetail {
    var detail = Sample.live
    detail.template = Sample.templateVersions[1]
    detail.meeting.templateID = "real-interview"
    return detail
}
