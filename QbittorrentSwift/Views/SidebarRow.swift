import SwiftUI

/// A sidebar entry. By default the glyph is monochrome and takes the system accent color
/// (turning white when the row is selected, like Finder). Passing `dotColor` instead shows
/// a colored dot — used for categories, the way Finder shows tag colors.
struct SidebarRow: View {
    let symbol: String
    let label: String
    var dotColor: Color? = nil

    var body: some View {
        Label {
            Text(label)
        } icon: {
            if let dotColor {
                Image(systemName: "circle.fill")
                    .font(.caption2)
                    .foregroundStyle(dotColor)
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
        SidebarRow(symbol: "circle.fill", label: "Movies", dotColor: .blue)
    }
    .frame(width: 220, height: 140)
}
