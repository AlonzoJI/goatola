import GoatolaKit
import GoatolaLook
import SwiftUI

struct TranscriptLine: View {
    let source: AudioSource
    let startMs: Int
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(source == .mic ? "Me" : "Them") \(LookFormat.clock(startMs))").textStyle(.detail)
                .foregroundStyle(.look(.gray))
            Text(verbatim: text).textStyle(.transcript).textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}
