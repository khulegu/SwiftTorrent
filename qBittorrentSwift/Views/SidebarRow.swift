import SwiftUI

/// A sidebar entry. By default the glyph is monochrome and takes the system accent color.
/// A category has a color of its own, for its icon or for a dot like the tags in Finder.
struct SidebarRow: View {
    let symbol: String
    let label: String
    var tint: Color? = nil
    /// Takes the place of the symbol.
    var sign: StatusSign? = nil
    /// Red, because it needs you.
    var isAlarm = false
    /// Without a colour the sidebar gives an icon one: the accent colour, or grey when the window
    /// isn't in front. A colour of its own has to go away then too.
    @Environment(\.appearsActive) private var isInFront

    var body: some View {
        Label {
            Text(label).foregroundStyle(isAlarm ? AnyShapeStyle(QB.error) : AnyShapeStyle(.primary))
        } icon: {
            if let sign {
                // As big as the system's symbols in the other rows.
                let image = Image(nsImage: sign.image).resizable().frame(width: 17, height: 17)
                if isAlarm, isInFront { image.foregroundStyle(QB.error) } else { image }
            } else {
                let image = Image(systemName: symbol).font(symbol == CategoryIcon.dot.symbol ? .caption2 : .body)
                if isInFront, let tint = isAlarm ? QB.error : tint { image.foregroundStyle(tint) } else { image }
            }
        }
        .lineLimit(1)
    }
}

#Preview {
    List {
        SidebarRow(symbol: "arrow.down.circle", label: "Downloading")
        SidebarRow(symbol: "film.fill", label: "Movies", tint: .blue)
        SidebarRow(symbol: "circle.fill", label: "Others", tint: .orange)
    }
    .frame(width: 220, height: 140)
}
