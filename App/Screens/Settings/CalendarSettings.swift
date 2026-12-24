import GoatolaKit
import GoatolaLook
import SwiftUI

/// Connects Google Calendar. The client ID and secret go to the Keychain and are never shown again.
struct CalendarSettings: View {
    let connection: CalendarConnection

    @State private var clientID = ""
    @State private var secret = ""
    @State private var isChanging = false

    private var needsClient: Bool { connection.access == .notSetUp || isChanging }

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            TwoToneHeadline("Google Calendar", detail: "Goatola only reads it. It never changes an event.", isBalanced: true)
            if needsClient { form } else { status }
            if let problem = connection.problem {
                Text(problem).textStyle(.body).foregroundStyle(.look(.ink))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(56)
        .frame(width: 640, alignment: .leading)
        .background(.look(.ground))
        .task { await connection.refresh() }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Copy both from your Desktop app client in Google Cloud. Goatola keeps them in this Mac’s Keychain.")
                .textStyle(.detail).foregroundStyle(.look(.gray))
                .fixedSize(horizontal: false, vertical: true)
            field("Client ID") { TextField("Client ID", text: $clientID, prompt: Text(verbatim: "")) }
            field("Client secret") { SecureField("Client secret", text: $secret, prompt: Text(verbatim: "")) }
            HStack(spacing: 8) {
                Button("Save", action: save)
                    .buttonStyle(.look(.main, size: .regular))
                    .disabled(clientID.isEmpty || secret.isEmpty || connection.work != nil)
                if isChanging {
                    Button("Cancel", action: clear).buttonStyle(.look(.quiet, size: .regular))
                    Button("Remove from this Mac") {
                        Task {
                            await connection.removeClient()
                            clear()
                        }
                    }
                    .buttonStyle(.look(.quiet, size: .regular))
                    .disabled(connection.work != nil)
                }
            }
        }
        .onSubmit(save)
    }

    private func field(_ name: String, @ViewBuilder _ input: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).textStyle(.label).foregroundStyle(.look(.ink)).accessibilityHidden(true)
            input()
                .textFieldStyle(.plain)
                .textStyle(.body)
                .autocorrectionDisabled()
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 8).fill(.look(.controlFill)))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.look(.controlBorder)))
        }
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(statusText).textStyle(.body).foregroundStyle(.look(.gray))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                switch connection.access {
                case .signedOut, .expired:
                    if connection.work == .connecting {
                        Button("Cancel") { connection.cancelConnecting() }.buttonStyle(.look(.quiet, size: .regular))
                    } else {
                        Button("Connect Google Calendar") { connection.connect() }
                            .buttonStyle(.look(.main, size: .regular)).disabled(connection.work != nil)
                        changeClient
                    }
                case .allowed:
                    Button("Disconnect") { Task { await connection.disconnect() } }
                        .buttonStyle(.look(.quiet, size: .regular)).disabled(connection.work != nil)
                    changeClient
                case nil where connection.problem != nil:
                    Button("Try again") { Task { await connection.refresh() } }
                        .buttonStyle(.look(.quiet, size: .regular))
                case .notSetUp, nil: EmptyView()
                }
            }
        }
    }

    private var changeClient: some View {
        Button("Change client") { isChanging = true }
            .buttonStyle(.look(.quiet, size: .regular)).disabled(connection.work != nil)
    }

    private var statusText: String {
        if connection.work == .connecting { return "Finish signing in to Google in your browser." }
        switch connection.access {
        case .signedOut: return "Your client is saved. Sign in to Google to finish."
        case .expired: return "Google ended the sign-in. Connect again to keep seeing your meetings."
        case .allowed:
            return connection.calendars.isEmpty
                ? "Connected." : "Connected. Goatola can read \(connection.calendars.formatted(Self.list))."
        case .notSetUp, nil: return ""
        }
    }

    /// Joins names without a comma before "and".
    private static let list = ListFormatStyle<StringStyle, [String]>.list(type: .and).locale(Locale(identifier: "en_GB"))

    private func save() {
        guard !clientID.isEmpty, !secret.isEmpty else { return }
        Task { if await connection.save(id: clientID, secret: secret) { clear() } }
    }

    private func clear() {
        clientID = ""
        secret = ""
        isChanging = false
    }
}
