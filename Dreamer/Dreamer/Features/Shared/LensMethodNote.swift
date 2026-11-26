import SwiftUI

/// The caption that marks Spiritual and Dream book as tradition, not science (IOS-15.4). Nothing
/// for Psychology, and nothing at all until Tony gives the wording (`Lens.methodNote`).
struct LensMethodNote: View {
    var lens: Lens

    var body: some View {
        if let note = lens.methodNote {
            Text(note).textStyle(.label, color: DS.Palette.textTertiary)
        }
    }
}
