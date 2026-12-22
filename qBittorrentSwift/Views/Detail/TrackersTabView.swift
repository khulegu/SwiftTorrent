import SwiftUI

struct TrackersTabView: View {
    @Environment(AppModel.self) private var model
    let torrent: Torrent
    @State private var selection = Set<TrackerInfo.ID>()

    var body: some View {
        Table(torrent.trackers, selection: $selection) {
            TableColumn("Tier") { Text($0.tier).foregroundStyle(.secondary) }
                .width(min: 36, ideal: 44)
            TableColumn("URL") { Text($0.url).lineLimit(1) }
                .width(min: 220, ideal: 340)
            TableColumn("Status") {
                Text($0.status.rawValue).foregroundStyle(RowTint(color: $0.status.tint))
            }
            .width(min: 80, ideal: 120)
            TableColumn("Seeds") { NumberCell(value: $0.seeds) }
                .width(min: 50, ideal: 64)
            TableColumn("Leeches") { NumberCell(value: $0.leeches) }
                .width(min: 56, ideal: 70)
            TableColumn("Downloaded") { NumberCell(value: $0.downloaded) }
                .width(min: 80, ideal: 90)
            TableColumn("Message") { Text($0.message).foregroundStyle(.secondary).lineLimit(1).help($0.message) }
                .width(min: 120, ideal: 200)
        }
        .tableStyle(.bordered(alternatesRowBackgrounds: true))
        .compactTable(growing: "URL")
        .contextMenu(forSelectionType: TrackerInfo.ID.self) { ids in
            Group {
                let urls = editable(ids)
                if !urls.isEmpty {
                    Button(urls.count > 1 ? "Reannounce to These" : "Reannounce to This One", systemImage: "antenna.radiowaves.left.and.right") { model.engine.reannounce(torrent.id, trackers: urls) }
                    Button(urls.count > 1 ? "Copy Addresses" : "Copy Address", systemImage: "doc.on.doc") { AppModel.copy(urls.joined(separator: "\n")) }
                    if urls.count == 1 { Button("Edit Address…", systemImage: "pencil") { model.ask(.editTracker(torrent.id, url: urls[0])) } }
                    Divider()
                } else {
                    Button("Reannounce to All", systemImage: "antenna.radiowaves.left.and.right") { model.forceReannounce(torrent.id) }
                }
                Button("Add Trackers…", systemImage: "plus") { model.ask(.addTracker(to: torrent.id)) }
                Button("Edit All…", systemImage: "list.bullet") { model.ask(.editTrackers(torrent.id)) }
                if !urls.isEmpty {
                    Divider()
                    Button(urls.count > 1 ? "Remove \(urls.count) Trackers" : "Remove Tracker", systemImage: "trash", role: .destructive) {
                        model.removeTrackers(torrent.id, urls: urls)
                    }
                }
            }
            .labelStyle(.titleAndIcon)
        }
        .onDeleteCommand {
            let urls = editable(selection)
            if !urls.isEmpty { model.removeTrackers(torrent.id, urls: urls) }
        }
    }

    private func editable(_ ids: Set<TrackerInfo.ID>) -> [String] {
        torrent.trackers.filter { ids.contains($0.id) && !$0.isPeerSource }.map(\.url)
    }
}

private struct NumberCell: View {
    let value: Int?

    var body: some View {
        Text(value.map { $0.formatted() } ?? "–")
            .monospacedDigit()
            .foregroundStyle(value == nil ? .tertiary : .primary)
    }
}

#Preview {
    TrackersTabView(torrent: MockData.make().torrents[0])
        .environment(AppModel())
        .frame(width: 640, height: 240)
}
