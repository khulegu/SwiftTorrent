import SwiftUI

struct HTTPSourcesTabView: View {
    @Environment(AppModel.self) private var model
    let torrent: Torrent
    @State private var selection = Set<String>()

    var body: some View {
        List(torrent.webSeeds, id: \.self, selection: $selection) { Text($0).lineLimit(1).truncationMode(.middle) }
            .listStyle(.inset(alternatesRowBackgrounds: true))
            .contextMenu(forSelectionType: String.self) { urls in
                Button("Add HTTP Sources…") { model.ask(.addWebSeeds(to: torrent.id)) }
                if !urls.isEmpty {
                    Divider()
                    if urls.count == 1 { Button("Edit…") { model.ask(.editWebSeed(torrent.id, url: urls.first!)) } }
                    Button("Copy") { AppModel.copy(urls.sorted().joined(separator: "\n")) }
                    Button("Remove", role: .destructive) { model.engine.removeWebSeeds(torrent.id, urls: Array(urls)) }
                }
            }
            .overlay {
                if torrent.webSeeds.isEmpty {
                    ContentUnavailableView {
                        Label("No HTTP Sources", systemImage: "link")
                    } description: {
                        Text("This torrent has no web seeds.")
                    } actions: {
                        Button("Add HTTP Sources…") { model.ask(.addWebSeeds(to: torrent.id)) }
                    }
                }
            }
    }
}

#Preview {
    HTTPSourcesTabView(torrent: MockData.make().torrents[0])
        .environment(AppModel())
        .frame(width: 480, height: 220)
}
