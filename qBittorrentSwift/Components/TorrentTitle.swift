import SwiftUI

/// The name of a torrent with its technical part in grey. With little room that part gives way first, and
/// then the title is cut in the middle, so the episode at its end stays.
struct TorrentTitle: View {
    let name: String
    let isQuiet: Bool

    var body: some View {
        let title = NameParts.title(of: name)
        if title.utf16.count < name.utf16.count, startsFromTheRight {
            // Hebrew, Arabic: only as one text the grey part comes on the left side.
            (Text(title).foregroundStyle(titleStyle) + Text(name.dropFirst(title.count)).foregroundStyle(.quiet)).lineLimit(1).truncationMode(.middle)
        } else {
            parts(title)
        }
    }

    private var titleStyle: AnyShapeStyle { isQuiet ? AnyShapeStyle(.quiet) : AnyShapeStyle(.primary) }

    private var startsFromTheRight: Bool {
        guard let letter = name.unicodeScalars.first(where: \.properties.isAlphabetic)?.value else { return false }
        return [0x590...0x8FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF, 0x10800...0x10FFF, 0x1E800...0x1EFFF].contains { $0.contains(letter) }
    }

    private func parts(_ title: String) -> some View {
        TitleFirst {
            Text(title).foregroundStyle(titleStyle).truncationMode(.middle)
            if title.utf16.count < name.utf16.count {
                Text(name.dropFirst(title.count)).foregroundStyle(.quiet).truncationMode(.tail)
            }
        }
        .lineLimit(1)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
    }
}

/// Two texts in a line. The first gets all it needs, and the second what is left.
private struct TitleFirst: Layout {
    /// Less than this shows no more than the dots.
    private let leastRest: CGFloat = 18

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }, all = sizes.reduce(0) { $0 + $1.width }
        return CGSize(width: min(all, proposal.width ?? all), height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let title = subviews.first else { return }
        let width = min(title.sizeThatFits(.unspecified).width, bounds.width)
        title.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: .init(width: width, height: bounds.height))
        guard subviews.count > 1 else { return }
        let room = bounds.width - width
        // There is no way to leave a view out, so without room it goes out of sight.
        let x = room < min(leastRest, subviews[1].sizeThatFits(.unspecified).width) ? bounds.maxX + 10_000 : bounds.minX + width
        subviews[1].place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: .init(width: max(room, 0), height: bounds.height))
    }
}

#Preview {
    VStack(alignment: .leading) {
        ForEach([420, 300, 200, 150, 110], id: \.self) { (width: CGFloat) in
            TorrentTitle(name: "Harbor.Lights.of.the.North.S02E05.1080p.WEB.H264-ORCA", isQuiet: false).frame(width: width, alignment: .leading).border(.quaternary)
        }
        TorrentTitle(name: "שלום עולם (2019) [1080p]", isQuiet: false)
    }
    .padding()
}
