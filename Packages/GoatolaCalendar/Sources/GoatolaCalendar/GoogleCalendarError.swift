import Foundation

/// What can go wrong between Goatola and Google, in words for the screen. Never holds what Google sent.
public enum GoogleCalendarError: Error, Sendable, Hashable, LocalizedError {
    case badClientID
    case missingSecret
    case notSetUp
    case signedOut
    case expired
    /// Jared pressed Cancel at Google, or his address is not a test user of the project.
    case refused
    /// Jared left a box unchecked at Google.
    case missingPermission
    case clientRejected
    case timedOut
    case browserDidNotOpen
    case offline
    /// The Google Cloud project does not have the Calendar API turned on.
    case apiOff
    case busy
    case failed(status: Int)

    public var errorDescription: String? {
        switch self {
        case .badClientID: "That is not a client ID. It ends in .apps.googleusercontent.com."
        case .missingSecret: "Enter the client secret too."
        case .notSetUp: "Enter your Google client ID and secret in Settings first."
        case .signedOut: "Connect Google Calendar in Settings."
        case .expired: "Google ended the sign-in. Connect again in Settings."
        case .refused:
            "Google did not give access. If your project is in Testing, add your address as a test user and try again."
        case .missingPermission: "Goatola needs both permissions to read your calendar. Connect again and check both boxes."
        case .clientRejected: "Google did not accept the client ID and secret. Check both in Google Cloud."
        case .timedOut: "The sign-in took too long. Try again."
        case .browserDidNotOpen: "Your browser did not open. Try again."
        case .offline: "Google could not be reached. Check your connection."
        case .apiOff: "The Google Calendar API is off. Turn it on for your project in Google Cloud."
        case .busy: "Google asked Goatola to wait. It will try again soon."
        case .failed(let status): "Google Calendar did not answer as expected (\(status)). Try again later."
        }
    }

    /// Only Jared can fix these, so trying again does not help.
    var endsWatching: Bool { [.notSetUp, .signedOut, .expired, .clientRejected].contains(self) }
}
