import SwiftUI

/// The name and the size, all the files in their folders, and one small line with the rest.
struct TorrentSummaryView: View {
    let torrent: TorrentSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SummaryHeader(torrent: torrent)
            Divider()
            SummaryFiles(items: torrent.items)
            if !torrent.comment.isEmpty {
                Divider()
                Text(verbatim: torrent.comment)
                    .lineLimit(3)
                    .textSelection(.enabled)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 9)
            }
            if torrent.isPrivate || torrent.created != nil || !torrent.trackers.isEmpty {
                Divider()
                SummaryFooter(torrent: torrent)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct SummaryHeader: View {
    let torrent: TorrentSummary

    var body: some View {
        HStack(spacing: 12) {
            if let icon = NSImage(named: "TorrentFile") {
                Image(nsImage: icon).resizable().frame(width: 52, height: 52).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: breakable(torrent.name))
                    .font(.title3.weight(.semibold))
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .accessibilityLabel(Text(verbatim: torrent.name))
                Text("\(Format.size(torrent.size)), ^[\(torrent.fileCount) file](inflect: true)")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .padding(.bottom, 12)
    }

    /// Lets a long name go on in the next line after a dot, without a hyphen that isn't in the name.
    private func breakable(_ name: String) -> String {
        name.reduce(into: "") { $0.append($1); if "._-".contains($1) { $0.append("\u{200B}") } }
    }
}

private struct SummaryFooter: View {
    let torrent: TorrentSummary

    var body: some View {
        // In the side of a Finder window there isn't room for everything.
        ViewThatFits(in: .horizontal) {
            line(hasTracker: true, hasDate: true)
            line(hasTracker: true, hasDate: false)
            line(hasTracker: !torrent.isPrivate, hasDate: false)
        }
        .lineLimit(1)
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 20)
        .padding(.vertical, 9)
    }

    private func line(hasTracker: Bool, hasDate: Bool) -> some View {
        HStack(spacing: 12) {
            if torrent.isPrivate {
                Label("Private", systemImage: "lock.fill").labelStyle(TightLabel()).foregroundStyle(.primary).fontWeight(.medium)
            }
            if hasTracker, let first = torrent.trackers.first {
                let others = torrent.trackers.count - 1
                Text(others > 0 ? "\(first) and \(others) more" : "\(first)").truncationMode(.middle)
            }
            Spacer(minLength: 0)
            if hasDate, let created = torrent.created {
                Text("Created \(created.formatted(date: .abbreviated, time: .omitted))")
            }
        }
    }
}

private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.icon.imageScale(.small); configuration.title }
    }
}

private struct SummaryFiles: View {
    let items: [TorrentSummary.Item]
    @State private var closed = Set<TorrentSummary.Item.ID>()

    private struct Row: Identifiable {
        let item: TorrentSummary.Item
        let depth: Int
        let isStriped: Bool
        var id: Int { item.id }
    }

    /// Flat, so that a torrent with thousands of files only makes the rows you can see.
    private var rows: [Row] {
        var rows: [Row] = []
        func add(_ items: [TorrentSummary.Item], depth: Int) {
            for item in items {
                rows.append(Row(item: item, depth: depth, isStriped: rows.count % 2 == 1))
                if let children = item.children, !closed.contains(item.id) { add(children, depth: depth + 1) }
            }
        }
        add(items, depth: 0)
        return rows
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(rows) { row in
                    SummaryRow(item: row.item, depth: row.depth, isClosed: closed.contains(row.id)) {
                        closed.formSymmetricDifference([row.id])
                    }
                    .background(.quinary.opacity(row.isStriped ? 1 : 0), in: .rect(cornerRadius: 6))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
    }
}

private struct SummaryRow: View {
    let item: TorrentSummary.Item
    let depth: Int
    let isClosed: Bool
    let toggle: () -> Void

    var body: some View {
        if item.children != nil {
            Button(action: toggle) { content }
                .buttonStyle(.plain)
                .accessibilityValue(isClosed ? "Closed" : "Open")
        } else {
            content.accessibilityElement(children: .combine)
        }
    }

    private var content: some View {
        HStack(spacing: 7) {
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(isClosed ? 0 : 90))
                .frame(width: 14)
                .opacity(item.children == nil ? 0 : 1)
                .accessibilityHidden(true)
            FileIcon(name: item.name, isDirectory: item.children != nil)
            Text(verbatim: item.name).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            Text(verbatim: Format.size(item.size)).foregroundStyle(.secondary).monospacedDigit().fixedSize()
        }
        // Deep folders stop moving to the right, or nothing would be left for the names.
        .padding(.leading, 2 + CGFloat(min(depth, 8)) * 22)
        .padding(.trailing, 8)
        .frame(height: 26)
        .contentShape(.rect)
    }
}
