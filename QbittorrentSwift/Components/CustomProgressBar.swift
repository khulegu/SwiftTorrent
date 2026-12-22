import SwiftUI

/// A native-feeling progress cell: a thin rounded capsule (accent fill over a quaternary
/// track) with the percentage trailing in monospaced digits — the Finder copy / App Store
/// download look. The fill is bounded to the bar's own height, so it never fights the
/// surrounding `Table` row the way a cell-spanning `GeometryReader` would.
struct CustomProgressBar: View {
    var value: Double
    var label: String? = nil
    var fill: Color = Color.accentColor
    /// Set when the bar sits on an emphasized (blue) selection highlight: the accent fill
    /// would blend into the highlight, so render the bar in white and flip the text colors.
    var emphasized: Bool = false

    private var clamped: Double { min(max(value, 0), 1) }
    private var text: String { label ?? Format.percent(value) }

    // On an emphasized row the cell background is the system selection blue, so the bar goes
    // white; text over the (white) filled part needs a dark color, text over the (blue) track
    // needs white. Off-selection it's the usual dark-on-light / white-on-accent split.
    private var trackColor: Color { emphasized ? Color.white.opacity(0.3) : Color(nsColor: .quaternaryLabelColor) }
    private var fillColor: Color { emphasized ? .white : fill }
    private var textOnTrack: Color { emphasized ? .white : .primary }
    private var textOnFill: Color { emphasized ? Color.accentColor : .white }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let fillWidth = width * clamped

            Capsule()
                .fill(trackColor)

            Capsule()
                .fill(fillColor)
                .frame(width: fillWidth)

            // Base text, shown over the unfilled track.
            Text(text)
                .font(.caption.monospacedDigit())
                .foregroundStyle(textOnTrack)
                .frame(width: width, height: geo.size.height, alignment: .center)

            // Same text masked to the filled portion, in the over-fill color.
            Text(text)
                .font(.caption.monospacedDigit())
                .foregroundStyle(textOnFill)
                .frame(width: width, height: geo.size.height, alignment: .center)
                .mask(alignment: .leading) {
                    Rectangle()
                        .frame(width: fillWidth)
                }
        }
        .frame(height: 14)
    }
}

#Preview {
    VStack(spacing: 10) {
        CustomProgressBar(value: 0.5)
            .background(.red.opacity(0.2))
        CustomProgressBar(value: 0.4)
            .background(.red.opacity(0.2))
        CustomProgressBar(value: 0.2, emphasized: true)
            .background(.blue.opacity(0.2))
    }
    .frame(width: 300)
}
