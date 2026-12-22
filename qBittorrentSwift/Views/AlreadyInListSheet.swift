import SwiftUI

/// Torrents that were added again. One dialog for all of them, and a question only when the new
/// sources have trackers to add.
struct AlreadyInList: Identifiable {
    struct Item: Identifiable {
        let id: Torrent.ID
        let name: String
        let state: TorrentState
        let progress: Double
        let isPrivate: Bool
        /// What the new source has and the torrent doesn't.
        var newTrackers: [String]
    }

    let id = UUID()
    var items: [Item] = []

    var newTrackerCount: Int { items.reduce(0) { $0 + $1.newTrackers.count } }

    /// - Parameter trackers: those of the new source.
    mutating func add(_ torrent: Torrent, trackers: [String]) {
        var known = Set(torrent.trackers.map(\.url))
        let index = items.firstIndex { $0.id == torrent.id }
        if let index { known.formUnion(items[index].newTrackers) }
        // The peers of a private torrent may only come from its own trackers.
        let new = torrent.isPrivate ? [] : trackers.filter { !$0.isEmpty && known.insert($0).inserted }
        if let index {
            items[index].newTrackers += new
        } else {
            items.append(Item(id: torrent.id, name: torrent.name, state: torrent.state, progress: torrent.progress,
                              isPrivate: torrent.isPrivate, newTrackers: new))
        }
    }
}

struct AlreadyInListSheet: View {
    let found: AlreadyInList
    let close: (_ addsTrackers: Bool) -> Void

    private var isMany: Bool { found.items.count > 1 }
    private var count: Int { found.newTrackerCount }

    var body: some View {
        DialogFrame(isMany ? "\(found.items.count) torrents are already in the list" : "This torrent is already in the list") {
            RowsBox(items: found.items, limit: 5) { item in
                TorrentLine(name: item.name, state: item.state, progress: item.progress, extra: isMany ? " · \(summary(of: item))" : "")
            }
            if !isMany, let item = found.items.first { news(of: item) }
        } buttons: {
            if count > 0 {
                CancelButton(title: "Don\u{2019}t Add") { close(false) }
                Button("Add \(counted(count, "Tracker"))") { close(true) }.keyboardShortcut(.defaultAction)
            } else {
                CloseButton(title: "OK") { close(false) }
            }
        }
    }

    private func summary(of item: AlreadyInList.Item) -> String {
        if item.newTrackers.isEmpty { return item.isPrivate ? "private" : "nothing new" }
        return counted(item.newTrackers.count, "new tracker")
    }

    @ViewBuilder
    private func news(of item: AlreadyInList.Item) -> some View {
        if item.isPrivate {
            Label("It\u{2019}s a private torrent, so its trackers stay as they are.", systemImage: "lock")
        } else if item.newTrackers.isEmpty {
            Text("The new source has no new trackers.")
        } else {
            Text(count == 1 ? "The new source has a tracker that this torrent doesn\u{2019}t have:" : "The new source has \(count) trackers that this torrent doesn\u{2019}t have:")
            RowsBox(items: item.newTrackers.map(NewTracker.init), limit: 6) { tracker in
                HStack(spacing: 8) {
                    Image(systemName: "plus.circle").foregroundStyle(.tint).accessibilityHidden(true)
                    Text(tracker.label).lineLimit(1).truncationMode(.middle).help(tracker.id)
                }
            }
        }
    }
}

private struct NewTracker: Identifiable {
    let id: String
    /// Without what every address has, like udp:// and /announce.
    var label: String {
        guard let url = URLComponents(string: id), let host = url.host else { return id }
        return url.port.map { "\(host):\($0)" } ?? host
    }
}

#if DEBUG
private func sample(_ sources: [(index: Int, trackers: [String])], isPrivate: Bool = false) -> some View {
    let torrents = MockData.make().torrents
    var found = AlreadyInList()
    for source in sources {
        var torrent = torrents[source.index]
        torrent.isPrivate = isPrivate
        found.add(torrent, trackers: source.trackers)
    }
    return AlreadyInListSheet(found: found) { _ in }
}

private let two = ["udp://open.stealth.si:80/announce", "https://tracker.example.org/announce"]

#Preview("New trackers") { sample([(1, two + ["udp://tracker.opentrackr.org:1337/announce"])]) }
#Preview("Nothing new") { sample([(1, ["udp://tracker.opentrackr.org:1337/announce"])]) }
#Preview("Private") { sample([(1, two)], isPrivate: true) }
#Preview("Three at once") { sample([(1, two), (0, [two[0]]), (2, [])]) }
#endif
