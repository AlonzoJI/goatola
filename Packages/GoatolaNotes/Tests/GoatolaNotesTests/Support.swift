import Foundation
import GoatolaKit
import Synchronization
import Testing

@testable import GoatolaNotes

enum Fixture {
    static func data(_ name: String) throws -> Data {
        let folder = try #require(Bundle.module.resourceURL).appending(path: "Fixtures")
        return try Data(contentsOf: folder.appending(path: name))
    }

    static func text(_ name: String) throws -> String { String(decoding: try data(name), as: UTF8.self) }

    /// Puts a note reply inside a provider's saved response.
    static func envelope(_ name: String, reply: String) throws -> Data {
        let escaped = String(decoding: try JSONEncoder().encode(try text(reply)), as: UTF8.self).dropFirst().dropLast()
        return Data(try text(name).replacing("REPLY", with: escaped).utf8)
    }
}

/// Answers from a list and keeps every request. Nothing reaches the network.
final class FakeAPI: Sendable {
    enum Answer: Sendable {
        case reply(Int, Data)
        case failure(URLError.Code)
    }

    private let state: Mutex<(answers: [Answer], requests: [URLRequest])>

    init(_ answers: [Answer]) { state = Mutex((answers, [])) }

    var requests: [URLRequest] { state.withLock { $0.requests } }

    var transport: HTTPTransport {
        HTTPTransport { request in
            let answer = self.state.withLock { state in
                state.requests.append(request)
                return state.answers.isEmpty ? .failure(.badURL) : state.answers.removeFirst()
            }
            switch answer {
            case .reply(let status, let data):
                return (data, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
            case .failure(let code): throw URLError(code)
            }
        }
    }

    func body(_ index: Int = 0) throws -> NSDictionary {
        let data = try #require(requests[index].httpBody)
        return try #require(try JSONSerialization.jsonObject(with: data) as? NSDictionary)
    }
}

let testKeys = FakeKeyStore(keys: [.openAI: "test-openai\n", .claude: "test-claude", .gemini: "test-gemini"])

func request(from detail: MeetingDetail = Sample.meeting) -> NoteRequest {
    NoteRequest(
        title: detail.meeting.title, startedAt: detail.meeting.startedAt, guests: detail.guests,
        raw: detail.notes?.raw ?? RawNotes(), segments: detail.segments, screens: detail.screens,
        template: Sample.templateVersions[0], files: Sample.templateFiles, myPart: detail.meeting.myPart)
}
