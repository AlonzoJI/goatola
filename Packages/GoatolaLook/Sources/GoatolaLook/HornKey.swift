import GoatolaKit
import SwiftUI

/// Says which rings are whose, and who is talking now.
public struct HornKey: View {
    private let talking: AudioSource?
    private let otherName: String
    private let colors: HornColors

    public init(talking: AudioSource?, otherName: String = "Your guest", colors: HornColors = .recording) {
        self.talking = talking
        self.otherName = otherName
        self.colors = colors
    }

    public var body: some View {
        HStack(spacing: 20) {
            entry("You", .mic)
            entry(otherName, .system)
        }
        .textStyle(.detail)
        .foregroundStyle(.look(.ink))
    }

    private func entry(_ name: String, _ source: AudioSource) -> some View {
        HStack(spacing: 7) {
            Rectangle().fill(.look(colors.color(for: source))).frame(width: 5, height: 16)
            Text(verbatim: talking == source ? "\(name), talking now" : name)
        }
        .accessibilityElement(children: .combine)
    }
}
