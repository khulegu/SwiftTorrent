import SwiftUI

struct DetailPanelView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()
            DetailTabBar()
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    @ViewBuilder
    private var content: some View {
        if let torrent = model.selectedTorrent {
            switch model.selectedDetailTab {
            case .general: GeneralTabView(torrent: torrent)
            case .trackers: TrackersTabView(torrent: torrent)
            case .peers: PeersTabView(torrent: torrent)
            case .httpSources: HTTPSourcesTabView()
            case .content: ContentTabView()
            case .speed: SpeedTabView()
            }
        } else {
            ContentUnavailableView("No Torrent Selected",
                                   systemImage: "arrow.up.arrow.down.circle",
                                   description: Text("Select a torrent to see its details."))
        }
    }
}

#Preview {
    DetailPanelView()
        .environment(AppModel())
        .frame(width: 720, height: 320)
}
