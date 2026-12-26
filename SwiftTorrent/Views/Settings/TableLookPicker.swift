import SwiftUI

/// The two looks of the list as small pictures, as macOS does it for light and dark.
struct TableLookPicker: View {
    @Binding var look: TableLook

    var body: some View {
        LabeledContent("Table") {
            HStack(spacing: 12) {
                ForEach(TableLook.allCases) { choice in
                    let isChosen = choice == look
                    Button { look = choice } label: {
                        VStack(spacing: 5) {
                            TableLookThumbnail(look: choice)
                                .padding(3)
                                .overlay { if isChosen { RoundedRectangle(cornerRadius: 9).strokeBorder(.tint, lineWidth: 2.5) } }
                            Text(choice.label).fontWeight(isChosen ? .medium : .regular)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
        }
    }
}

/// Five rows: where the name ends, and how many columns come after it.
private struct TableLookThumbnail: View {
    let look: TableLook
    private static let progress = [0.4, 0.75, 1, 1, 0.3], shorter: [CGFloat] = [0, 9, 3, 12, 6]

    var body: some View {
        let widths: [CGFloat] = look == .minimal ? [50, 32, 9] : [18, 8, 20, 13, 9, 7], bar = look == .minimal ? 1 : 2
        HStack(spacing: 0) {
            Color(nsColor: .quaternaryLabelColor).frame(width: 20)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Self.progress.indices, id: \.self) { row in
                    let progress = Self.progress[row]
                    HStack(spacing: look == .minimal ? 4 : 5) {
                        ForEach(widths.indices, id: \.self) { column in
                            if column == bar {
                                Color(nsColor: .quaternaryLabelColor)
                                    .overlay(alignment: .leading) {
                                        Rectangle().fill(.tint).opacity(look == .minimal && progress == 1 ? 0.4 : 1).frame(width: widths[column] * progress)
                                    }
                                    .clipShape(.rect(cornerRadius: 2))
                                    .frame(width: widths[column], height: 6)
                            } else {
                                Capsule().fill(column == 0 ? .secondary : .tertiary)
                                    .frame(width: column == 0 ? widths[0] - Self.shorter[row] * (look == .minimal ? 1 : 0.5) : widths[column], height: 3)
                                    .frame(width: widths[column], alignment: .leading)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .frame(width: 132, height: 76)
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(.rect(cornerRadius: 7))
        .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(.quaternary) }
        .accessibilityHidden(true)
    }
}

#Preview {
    @Previewable @State var look = TableLook.minimal
    Form { TableLookPicker(look: $look) }.formStyle(.grouped).frame(width: 540)
}
