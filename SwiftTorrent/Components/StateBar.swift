import SwiftUI

/// The progress bar of the Minimal table, with the state in it: "Downloading 38%". A torrent that is complete has a
/// pale bar, so the strong blue is only where something still has to come in.
struct StateBar: View {
    let state: TorrentState
    let progress: Double
    var isForced = false

    @Environment(\.backgroundProminence) private var prominence
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let selected = prominence == .increased, fraction = min(max(progress, 0), 1), shape = RoundedRectangle(cornerRadius: 4)

        GeometryReader { geometry in
            let label = label.frame(width: geometry.size.width, height: geometry.size.height)

            Rectangle()
                .fill(selected ? .white : state.progressTint)
                .opacity(isComplete ? selected ? 0 : 0.26 : 1)
                .frame(width: geometry.size.width * fraction)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(selected ? Color.white.opacity(0.22) : Color(nsColor: .quaternaryLabelColor))
                .clipShape(shape)
            label
                .foregroundStyle(selected ? .white : .primary)
            if !isComplete {
                // The same text in the colour that reads on the filled part.
                label
                    .foregroundStyle(selected ? Color.accentColor : CustomProgressBar.textOnFill(colorScheme, contrast))
                    .mask(alignment: .leading) { Rectangle().frame(width: geometry.size.width * fraction) }
            }
        }
        .frame(height: 16)
        .help(fullLabel)
        .accessibilityElement()
        .accessibilityLabel("State")
        .accessibilityValue(fullLabel)
    }

    private var label: some View {
        HStack(spacing: 4) {
            Text((showsForced ? "[F] " : "") + state.shortName).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if let percent { Text(percent).monospacedDigit().fixedSize() }
        }
        .font(.caption)
        .lineLimit(1)
        .padding(.horizontal, 6)
    }

    private var isComplete: Bool { progress >= 1 }
    private var showsForced: Bool { isForced && !state.isPaused }
    /// Whole numbers, and never 100 before it is complete.
    private var percent: String? { isComplete || state == .downloadingMetadata ? nil : "\(Int(min(max(progress, 0), 1) * 100))%" }
    private var fullLabel: String { (showsForced ? "[F] " : "") + state.displayName + (state == .downloadingMetadata ? "" : ", " + Format.percent(progress)) }
}

#Preview {
    VStack(spacing: 6) {
        ForEach(TorrentState.allCases) { state in
            HStack {
                StateBar(state: state, progress: 0.38)
                StateBar(state: state, progress: 1)
                StateBar(state: state, progress: 0.72, isForced: true)
                StateBar(state: state, progress: 0.72).padding(3).environment(\.backgroundProminence, .increased).background(.blue)
                StateBar(state: state, progress: 1).padding(3).environment(\.backgroundProminence, .increased).background(.blue)
            }
        }
    }
    .padding()
    .frame(width: 660)
}
