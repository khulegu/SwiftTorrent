import SwiftUI

// Liquid Glass where there is any, only for controls that float over the list. Before macOS 26 they get the older blur.

/// A round button on a picture. Slightly dark, so that the white sign is clear on a light picture too.
struct PictureButtonGlass: ViewModifier {
    func body(content: Content) -> some View {
        let label = content
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .contentShape(.circle)
        if #available(macOS 26, *) {
            label.background(.black.opacity(0.25), in: .circle).glassEffect(.clear.interactive(), in: .circle)
        } else {
            label.background(.black.opacity(0.35), in: .circle).background(.ultraThinMaterial, in: .circle)
        }
    }
}
