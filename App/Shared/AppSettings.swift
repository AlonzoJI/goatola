import Foundation
import GoatolaKit
import GoatolaNotes
import Observation

enum Appearance: String, CaseIterable {
    case system, light, dark

    var name: String {
        switch self {
        case .system: "Match this Mac"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

extension ModelProvider {
    var displayName: String {
        switch self {
        case .openAI: "OpenAI"
        case .claude: "Claude"
        case .gemini: "Gemini"
        case .compatible: "Another model"
        }
    }
}

/// Choices that are not secret. Keys go to the Keychain through `Services.keys`.
@MainActor @Observable
final class AppSettings {
    var provider: ModelProvider { didSet { defaults.set(provider.rawValue, forKey: "provider") } }
    /// The chosen model for each provider, by its raw value.
    private var models: [String: String] { didSet { defaults.set(models, forKey: "models") } }
    var compatibleAddress: String { didSet { defaults.set(compatibleAddress, forKey: "compatibleAddress") } }
    /// Where the key for another model may be sent. Empty when it was saved for no address.
    var compatibleKeyOrigin: String { didSet { defaults.set(compatibleKeyOrigin, forKey: Self.keyOriginName) } }
    nonisolated static let keyOriginName = "compatibleKeyOrigin"
    var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }

    var obsidianFolder: URL? {
        didSet { defaults.set(obsidianFolder?.path(percentEncoded: false), forKey: "obsidianFolder") }
    }
    var savesEveryMeeting: Bool { didSet { defaults.set(savesEveryMeeting, forKey: "savesEveryMeeting") } }
    var includesTranscript: Bool { didSet { defaults.set(includesTranscript, forKey: "includesTranscript") } }

    var showsAllDay: Bool { didSet { defaults.set(showsAllDay, forKey: "showsAllDay") } }
    var showsDeclined: Bool { didSet { defaults.set(showsDeclined, forKey: "showsDeclined") } }
    var showsWithoutGuests: Bool { didSet { defaults.set(showsWithoutGuests, forKey: "showsWithoutGuests") } }

    var offersToWatch: Bool { didSet { defaults.set(offersToWatch, forKey: "offersToWatch") } }
    /// How long audio and screens stay after a meeting.
    var keepDays: Int { didSet { defaults.set(keepDays, forKey: "keepDays") } }
    static let usualKeepDays = 7

    var hasFinishedSetup: Bool { didSet { defaults.set(hasFinishedSetup, forKey: "hasFinishedSetup") } }

    private let defaults: UserDefaults

    init(_ defaults: UserDefaults) {
        self.defaults = defaults
        provider = defaults.string(forKey: "provider").flatMap(ModelProvider.init) ?? NoteWriters.defaultProvider
        models = defaults.dictionary(forKey: "models") as? [String: String] ?? [:]
        compatibleAddress = defaults.string(forKey: "compatibleAddress") ?? ""
        appearance = defaults.string(forKey: "appearance").flatMap(Appearance.init) ?? .system
        obsidianFolder = defaults.string(forKey: "obsidianFolder").map { URL(filePath: $0, directoryHint: .isDirectory) }
        savesEveryMeeting = defaults.bool(forKey: "savesEveryMeeting")
        includesTranscript = defaults.bool(forKey: "includesTranscript")
        showsAllDay = defaults.bool(forKey: "showsAllDay")
        showsDeclined = defaults.bool(forKey: "showsDeclined")
        showsWithoutGuests = defaults.bool(forKey: "showsWithoutGuests")
        offersToWatch = defaults.object(forKey: "offersToWatch") as? Bool ?? true
        // A missing or broken number must never delete recordings early.
        let days = defaults.integer(forKey: "keepDays")
        keepDays = days > 0 ? days : Self.usualKeepDays
        hasFinishedSetup = defaults.bool(forKey: "hasFinishedSetup")
        compatibleKeyOrigin = defaults.string(forKey: Self.keyOriginName) ?? ""
        if defaults.object(forKey: Self.keyOriginName) == nil {
            // A key saved before this was tracked belongs to the address in use now. This happens once.
            compatibleKeyOrigin = compatibleURL?.origin ?? ""
            defaults.set(compatibleKeyOrigin, forKey: Self.keyOriginName)
        }
    }

    /// Empty until one is chosen, except for the default provider.
    func model(for provider: ModelProvider) -> String {
        models[provider.rawValue] ?? (provider == NoteWriters.defaultProvider ? NoteWriters.defaultModel : "")
    }

    func setModel(_ model: String, for provider: ModelProvider) {
        let model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        models[provider.rawValue] = model.isEmpty ? nil : model
    }

    /// Nil until the address is one Goatola can call.
    var compatibleURL: URL? {
        guard let url = URL(string: compatibleAddress.trimmingCharacters(in: .whitespacesAndNewlines)),
            ["http", "https"].contains(url.scheme?.lowercased()), url.host()?.isEmpty == false
        else { return nil }
        return url
    }

    func eventFilter(watching calendars: [WatchedCalendar]) -> EventFilter {
        EventFilter(
            calendarIDs: Set(calendars.map(\.id)), includeAllDay: showsAllDay, includeDeclined: showsDeclined,
            includeWithoutGuests: showsWithoutGuests)
    }
}
