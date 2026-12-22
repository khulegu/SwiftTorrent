import SwiftUI

struct PeersTabView: View {
    @Environment(AppModel.self) private var model
    let torrent: Torrent
    @State private var selection = Set<Peer.ID>()

    var body: some View {
        if torrent.peers.isEmpty {
            ContentUnavailableView {
                Label("No Peers", systemImage: "person.2.slash")
            } description: {
                Text("This torrent has no connected peers.")
            } actions: {
                Button("Add Peers…") { model.ask(.addPeers(to: torrent.id)) }
            }
        } else {
            Table(torrent.peers, selection: $selection) {
                TableColumn("IP") { peer in
                    HStack(spacing: 5) {
                        let country = CountryLookup.shared.flag(for: peer.ip)
                        if !country.flag.isEmpty { Text(country.flag).help(country.name) }
                        else if !peer.countryFlag.isEmpty { Text(peer.countryFlag) }
                        Text(peer.address).monospacedDigit()
                    }
                }
                .width(min: 164, ideal: 170)
                TableColumn("Connection") { Text($0.connection).foregroundStyle(.secondary) }
                    .width(min: 76, ideal: 76)
                TableColumn("Flags") { Text($0.flags).foregroundStyle(.secondary) }
                    .width(min: 64, ideal: 74)
                TableColumn("Client") { Text($0.client).lineLimit(1) }
                    .width(min: 110, ideal: 140)
                TableColumn("Progress") { CustomProgressBar(value: $0.progress) }
                    .width(min: 80, ideal: 104)
                TableColumn("Down Speed") {
                    Text(Format.speed($0.downSpeed)).monospacedDigit()
                        .foregroundStyle(RowTint(color: $0.downSpeed > 0 ? QB.downloading : .secondary))
                }
                .width(min: 84, ideal: 84)
                TableColumn("Up Speed") {
                    Text(Format.speed($0.upSpeed)).monospacedDigit()
                        .foregroundStyle(RowTint(color: $0.upSpeed > 0 ? QB.seeding : .secondary))
                }
                .width(min: 78, ideal: 78)
                TableColumn("Downloaded") { Text(Format.size($0.downloaded)).monospacedDigit() }
                    .width(min: 80, ideal: 100)
                TableColumn("Uploaded") { Text(Format.size($0.uploaded)).monospacedDigit() }
                    .width(min: 80, ideal: 100)
            }
            .tableStyle(.bordered(alternatesRowBackgrounds: true))
            .compactTable(growing: "Client")
            .contextMenu(forSelectionType: Peer.ID.self) { addresses in
                Group {
                    if !addresses.isEmpty {
                        Button(addresses.count > 1 ? "Copy Addresses" : "Copy Address", systemImage: "doc.on.doc") {
                            AppModel.copy(addresses.sorted().joined(separator: "\n"))
                        }
                    }
                    Button("Add Peers…", systemImage: "plus") { model.ask(.addPeers(to: torrent.id)) }
                    if !addresses.isEmpty {
                        Divider()
                        Button(addresses.count > 1 ? "Ban \(addresses.count) Peers" : "Ban Peer", systemImage: "nosign", role: .destructive) {
                            model.banPeers(torrent.peers.filter { addresses.contains($0.id) })
                        }
                    }
                }
                .labelStyle(.titleAndIcon)
            }
        }
    }
}

#Preview {
    PeersTabView(torrent: MockData.make().torrents[0])
        .environment(AppModel())
        .frame(width: 640, height: 280)
}
