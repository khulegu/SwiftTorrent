import SwiftUI

// Liquid Glass where there is any, only for controls that float over the list. Before macOS 26 they get the older blur.

/// The answers of the search field.
struct FloatingPanel: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(.regular, in: .rect(cornerRadius: 16))
        } else {
            content.background(.regularMaterial, in: .rect(cornerRadius: 12)).shadow(radius: 14, y: 6)
        }
    }
}

/// A capsule with a few actions.
struct FloatingCapsule: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(.regular, in: .capsule)
        } else {
            content.background(.regularMaterial, in: .capsule)
                .overlay { Capsule().strokeBorder(.separator) }
                .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
        }
    }
}

/// A strip along the bottom of the window.
struct GlassStrip: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(.regular, in: .rect)
        } else {
            content.background(.bar).overlay(alignment: .top) { Divider() }
        }
    }
}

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
