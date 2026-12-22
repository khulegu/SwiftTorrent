import SwiftUI

struct PeersTabView: View {
    let torrent: Torrent

    var body: some View {
        if torrent.peers.isEmpty {
            ContentUnavailableView("No Peers", systemImage: "person.2.slash",
                                   description: Text("This torrent has no connected peers."))
        } else {
            Table(torrent.peers) {
                TableColumn("IP") { peer in
                    HStack(spacing: 5) {
                        Text(peer.countryFlag)
                        Text(peer.address).monospacedDigit()
                    }
                }
                .width(min: 150, ideal: 200)
                TableColumn("Connection") { Text($0.connection).foregroundStyle(.secondary) }
                    .width(min: 70, ideal: 90)
                TableColumn("Flags") { Text($0.flags).foregroundStyle(.secondary) }
                    .width(min: 70, ideal: 90)
                TableColumn("Client") { Text($0.client).lineLimit(1) }
                    .width(min: 130, ideal: 180)
                TableColumn("Progress") { CustomProgressBar(value: $0.progress) }
                    .width(min: 80, ideal: 110)
                TableColumn("Down Speed") {
                    Text(Format.speed($0.downSpeed)).monospacedDigit()
                        .foregroundStyle($0.downSpeed > 0 ? QB.downloading : .primary)
                }
                .width(min: 80, ideal: 96)
                TableColumn("Up Speed") {
                    Text(Format.speed($0.upSpeed)).monospacedDigit()
                        .foregroundStyle($0.upSpeed > 0 ? QB.seeding : .primary)
                }
                .width(min: 70, ideal: 90)
                TableColumn("Downloaded") { Text(Format.size($0.downloaded)).monospacedDigit() }
                    .width(min: 80, ideal: 100)
                TableColumn("Uploaded") { Text(Format.size($0.uploaded)).monospacedDigit() }
                    .width(min: 80, ideal: 100)
            }
            .tableStyle(.inset(alternatesRowBackgrounds: true))
        }
    }
}

#Preview {
    PeersTabView(torrent: MockData.make().torrents[0])
        .frame(width: 640, height: 280)
}
