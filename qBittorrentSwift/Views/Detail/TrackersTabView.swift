import SwiftUI

struct TrackersTabView: View {
    let torrent: Torrent

    var body: some View {
        Table(torrent.trackers) {
            TableColumn("Tier") { Text($0.tier).foregroundStyle(.secondary) }
                .width(min: 36, ideal: 44)
            TableColumn("URL") { Text($0.url).lineLimit(1) }
                .width(min: 220, ideal: 340)
            TableColumn("Status") {
                Text($0.status.rawValue).foregroundStyle($0.status.tint)
            }
            .width(min: 80, ideal: 100)
            TableColumn("Peers") { Text("\($0.peers)").monospacedDigit() }
                .width(min: 50, ideal: 64)
            TableColumn("Seeds") { Text("\($0.seeds)").monospacedDigit() }
                .width(min: 50, ideal: 64)
            TableColumn("Leeches") { Text("\($0.leeches)").monospacedDigit() }
                .width(min: 56, ideal: 70)
            TableColumn("Downloaded") { Text("\($0.downloaded)").monospacedDigit() }
                .width(min: 80, ideal: 100)
            TableColumn("Message") { Text($0.message).foregroundStyle(.secondary).lineLimit(1) }
                .width(min: 120, ideal: 200)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: true))
    }
}

#Preview {
    TrackersTabView(torrent: MockData.make().torrents[0])
        .frame(width: 640, height: 240)
}
