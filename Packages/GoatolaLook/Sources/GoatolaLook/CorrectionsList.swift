import GoatolaKit
import SwiftUI

/// Words that may have been misheard, with what they should say.
public struct CorrectionsList: View {
    private let corrections: [Correction]
    @Binding private var chosen: Set<String>
    private let onFix: ([Correction], CorrectionScope) -> Void
    @LookScale private var scale

    /// - Parameter chosen: The IDs of the ticked corrections.
    public init(
        _ corrections: [Correction], chosen: Binding<Set<String>>,
        onFix: @escaping ([Correction], CorrectionScope) -> Void
    ) {
        self.corrections = corrections
        _chosen = chosen
        self.onFix = onFix
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(corrections.count == 1 ? "1 correction" : "\(corrections.count) corrections")
                .textStyle(.label)
                .foregroundStyle(.look(.ink))
                .accessibilityAddTraits(.isHeader)
            ForEach(corrections) { correction in
                Toggle(isOn: isChosen(correction)) { words(for: correction) }
                    .toggleStyle(.lookCheckbox())
                    .frame(minHeight: 30 * scale)
            }
            HStack(spacing: 8) {
                Button("Fix everywhere") { fix(.everywhere) }
                    .buttonStyle(.look(.main, size: .regular))
                Button("Only here") { fix(.onlyHere) }
                    .buttonStyle(.look(.quiet, size: .regular))
            }
            .padding(.top, 4)
            .disabled(picked.isEmpty)
        }
    }

    private var picked: [Correction] { corrections.filter { chosen.contains($0.id) } }

    private func fix(_ scope: CorrectionScope) { onFix(picked, scope) }

    private func words(for correction: Correction) -> some View {
        let heard = Text(verbatim: correction.heard).strikethrough().foregroundStyle(.look(.gray))
        let suggested = Text(verbatim: correction.suggested).foregroundStyle(.look(.ink))
        return Text("\(heard) \(suggested)")
            .textStyle(.transcript)
            .accessibilityLabel(Text(verbatim: "Change \(correction.heard) to \(correction.suggested)"))
    }

    private func isChosen(_ correction: Correction) -> Binding<Bool> {
        Binding {
            chosen.contains(correction.id)
        } set: { isOn in
            if isOn { chosen.insert(correction.id) } else { chosen.remove(correction.id) }
        }
    }
}
