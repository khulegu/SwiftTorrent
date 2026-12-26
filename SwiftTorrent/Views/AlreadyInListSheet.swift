import SwiftUI

/// Torrents that were added again. One dialog for all of them, and a question only when the new
/// sources have trackers to add.
struct AlreadyInList: Identifiable {
    struct Item: Identifiable {
        let id: Torrent.ID
        let name: String
        let state: TorrentState
        let progress: Double
        let size: Int64
        let ratio: Double
        let isPrivate: Bool
        let poster: Poster?
        /// What the new source has and the torrent doesn't.
        var newTrackers: [String]
    }

    let id = UUID()
    var items: [Item] = []

    var newTrackerCount: Int { items.reduce(0) { $0 + $1.newTrackers.count } }

    /// - Parameter trackers: those of the new source.
    @MainActor mutating func add(_ torrent: Torrent, trackers: [String]) {
        var known = Set(torrent.trackers.map(\.url))
        let index = items.firstIndex { $0.id == torrent.id }
        if let index { known.formUnion(items[index].newTrackers) }
        // The peers of a private torrent may only come from its own trackers.
        let new = torrent.isPrivate ? [] : trackers.filter { !$0.isEmpty && known.insert($0).inserted }
        if let index {
            items[index].newTrackers += new
        } else {
            items.append(Item(id: torrent.id, name: torrent.name, state: torrent.state, progress: torrent.progress,
                              size: torrent.size, ratio: torrent.ratio, isPrivate: torrent.isPrivate,
                              poster: PosterStore.shared.poster(for: torrent), newTrackers: new))
        }
    }
}

/// A card with the torrent itself: what you wanted to add is here already.
struct AlreadyInListSheet: View {
    enum Answer { case cancel, show(addsTrackers: Bool) }

    let found: AlreadyInList
    let close: (Answer) -> Void
    @State private var addsTrackers = true

    private var isMany: Bool { found.items.count > 1 }

    var body: some View {
        VStack(spacing: 10) {
            icon
            Text(isMany ? "\(found.items.count) torrents are already here" : "Already in your list")
                .font(.headline).accessibilityAddTraits(.isHeader)
            if isMany {
                RowsBox(items: found.items, limit: 5) { item in
                    TorrentLine(name: item.name, state: item.state, progress: item.progress, extra: " · \(summary(of: item))")
                }
            } else if let item = found.items.first {
                one(item)
            }
            if found.newTrackerCount > 0 {
                Toggle(trackersLabel, isOn: $addsTrackers)
                    .toggleStyle(.checkbox)
                    .help(found.items.flatMap(\.newTrackers).joined(separator: "\n"))
                    .padding(.top, 2)
            }
            HStack(spacing: 8) {
                Button(role: .cancel) { close(.cancel) } label: { Text("Cancel").frame(maxWidth: .infinity) }
                    .keyboardShortcut(.cancelAction)
                Button { close(.show(addsTrackers: addsTrackers)) } label: { Text("Show in List").frame(maxWidth: .infinity) }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 8)
        }
        .padding(20)
        .frame(width: 340)
    }

    private var icon: some View {
        Group {
            if !isMany, let poster = found.items.first?.poster { PosterImage(poster: poster, width: 84) } else { TorrentIcon().frame(width: 84, height: 84) }
        }
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 24)).foregroundStyle(.white, .green)
                    .background(Circle().fill(.background).padding(-2))
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func one(_ item: AlreadyInList.Item) -> some View {
        Text(item.name).multilineTextAlignment(.center).lineLimit(3).truncationMode(.middle).help(item.name)
            .fixedSize(horizontal: false, vertical: true)
        CustomProgressBar(value: item.progress)
        VStack(spacing: 4) {
            Text("\(item.state.displayName), \(Format.size(item.size)), ratio \(Format.ratio(item.ratio))")
            if item.isPrivate { Label("Private: its trackers stay as they are.", systemImage: "lock") }
        }
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
    }

    private var trackersLabel: String {
        found.newTrackerCount == 1 ? "Add the new tracker" : "Add \(isMany ? "the" : "its") \(found.newTrackerCount) new trackers"
    }

    private func summary(of item: AlreadyInList.Item) -> String {
        if item.newTrackers.isEmpty { return item.isPrivate ? "private" : "nothing new" }
        return counted(item.newTrackers.count, "new tracker")
    }
}

#if DEBUG
@MainActor private func sample(_ sources: [(index: Int, trackers: [String])], isPrivate: Bool = false) -> some View {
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
