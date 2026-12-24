// Adapted from JuanQuenga/skydive-ios (Apache License 2.0,
// Copyright 2026 Raynan Wuyep and cell-use contributors).
// Modified for SkyDive: legacy UI adoption, mic level wired into strength.

import SwiftUI

/// Clip the rendered artwork to the original vector silhouette. Fill the
/// mark's negative space so the dark cursor remains visible at small sizes.
struct SkydiveEmblem: View {
    let size: CGFloat
    var compact = false

    var body: some View {
        Image(compact ? "SkydiveIcon" : "SkydiveHero")
            .resizable()
            .frame(width:size,height:size)
            .scaleEffect(compact ? 1.185 : 1.235)
            .mask {
                ZStack {
                    Image("SkydiveMark").resizable()
                    Circle().frame(width:size*0.49,height:size*0.49)
                }.frame(width:size,height:size)
            }
            .accessibilityLabel("Skydive")
    }
}
