import SwiftUI

struct HTTPSourcesTabView: View {
    @Environment(AppModel.self) private var model
    let torrent: Torrent
    @State private var selection = Set<String>()

    var body: some View {
        List(torrent.webSeeds, id: \.self, selection: $selection) { Text($0).lineLimit(1).truncationMode(.middle) }
            .listStyle(.inset(alternatesRowBackgrounds: true))
            .contextMenu(forSelectionType: String.self) { urls in
                Group {
                    if !urls.isEmpty {
                        Button(urls.count > 1 ? "Copy Addresses" : "Copy Address", systemImage: "doc.on.doc") { AppModel.copy(urls.sorted().joined(separator: "\n")) }
                        if urls.count == 1 { Button("Edit Address…", systemImage: "pencil") { model.ask(.editWebSeed(torrent.id, url: urls.first!)) } }
                        Divider()
                    }
                    Button("Add HTTP Sources…", systemImage: "plus") { model.ask(.addWebSeeds(to: torrent.id)) }
                    if !urls.isEmpty {
                        Divider()
                        Button(urls.count > 1 ? "Remove \(urls.count) HTTP Sources" : "Remove HTTP Source", systemImage: "trash", role: .destructive) { model.engine.removeWebSeeds(torrent.id, urls: Array(urls)) }
                    }
                }
                .labelStyle(.titleAndIcon)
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
