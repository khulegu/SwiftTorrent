import SwiftUI

/// The progress cell: a rounded rectangle with the percentage on it. In a selected row it turns
/// white, following the row's own background, so it also looks right when the window is inactive.
struct CustomProgressBar: View {
    var value: Double
    var fill: Color = .accentColor

    @Environment(\.backgroundProminence) private var prominence
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let selected = prominence == .increased
        let fraction = min(max(value, 0), 1)

        let shape = RoundedRectangle(cornerRadius: 4)

        GeometryReader { geometry in
            let label = Text(Format.percent(value))
                .font(.caption.monospacedDigit())
                .frame(width: geometry.size.width, height: geometry.size.height)

            // Cut to the outer shape, so a small part looks like the start of the bar and not like a dot.
            Rectangle()
                .fill(selected ? .white : fill)
                .frame(width: geometry.size.width * fraction)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(selected ? Color.white.opacity(0.3) : Color(nsColor: .quaternaryLabelColor))
                .clipShape(shape)
            label
                .foregroundStyle(selected ? .white : .primary)
            // The same text in the colour that reads on the filled part.
            label
                .foregroundStyle(selected ? Color.accentColor : Self.textOnFill(colorScheme, contrast))
                .mask(alignment: .leading) { Rectangle().frame(width: geometry.size.width * fraction) }
        }
        .frame(height: 14)
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue(Format.percent(value))
    }

    /// Increase Contrast makes the blue lighter in the dark look, too light for white.
    static func textOnFill(_ scheme: ColorScheme, _ contrast: ColorSchemeContrast) -> Color { scheme == .dark && contrast == .increased ? .black : .white }
}

#Preview {
    VStack(spacing: 10) {
        CustomProgressBar(value: 0.5)
        CustomProgressBar(value: 1, fill: QB.errorBar)
        CustomProgressBar(value: 0.2)
            .environment(\.backgroundProminence, .increased)
            .background(.blue)
    }
    .padding()
    .frame(width: 300)
}
