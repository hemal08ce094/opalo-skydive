// Copyright © 2026 Hemal Modi. All rights reserved.

import SwiftUI

/// What the opal is saying. Colour never says it alone: the words are always beside it.
enum OpalMood: String, Sendable {
    case ready, listening, working, asking, done, offline

    var image: String { "Opal" + rawValue.capitalized }
    /// The same stone with the light up, or with the light in the small piece while working.
    var litImage: String? {
        switch self {
        case .working: "OpalWorkingNext"
        case .offline: nil
        default: image + "Lit"
        }
    }
}

/// A still of the opal, for places that can't run Metal. The light spreads
/// past `size`, so leave a little room around it.
struct SkydiveEmblem: View {
    static let spread = 1.6
    let size: CGFloat
    var mood = OpalMood.ready
    var lit = false

    var body: some View {
        Image(lit ? mood.litImage ?? mood.image : mood.image)
            .resizable()
            .frame(width:size*Self.spread,height:size*Self.spread)
            .frame(width:size,height:size)
            .accessibilityLabel("Opalo")
    }
}
