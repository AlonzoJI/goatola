import GoatolaLook
import SwiftUI

/// A plain stand-in. Stage 4 replaces it.
struct LibraryScreen: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                TwoToneHeadline("Library.", detail: "Your meetings, newest first.")
                MeetingRows(limit: 200)
            }
            .padding(56)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
