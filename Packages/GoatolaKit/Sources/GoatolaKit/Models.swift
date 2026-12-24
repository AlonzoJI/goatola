import Foundation

public enum ModelProvider: String, Codable, Sendable, CaseIterable {
    case openAI
    case claude
    case gemini
    /// Any OpenAI-compatible address, including a model running on this Mac.
    case compatible
}

public struct ModelInfo: Codable, Sendable, Hashable, Identifiable {
    /// The name the provider's API expects.
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}
