import SwiftUI

/// A sidebar entry. By default the glyph is monochrome and takes the system accent color.
/// A category has a color of its own, for its icon or for a dot like the tags in Finder.
struct SidebarRow: View {
    let symbol: String
    let label: String
    var tint: Color? = nil
    /// Takes the place of the symbol.
    var sign: StatusSign? = nil

    var body: some View {
        Label {
            Text(label)
        } icon: {
            if let sign {
                // As big as the system's symbols in the other rows.
                Image(nsImage: sign.image).resizable().frame(width: 17, height: 17)
            } else if let tint {
                Image(systemName: symbol)
                    .font(symbol == CategoryIcon.dot.symbol ? .caption2 : .body)
                    .foregroundStyle(tint)
            } else {
                Image(systemName: symbol)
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
