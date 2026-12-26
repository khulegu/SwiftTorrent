import SwiftUI

struct DetailPanelView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

        VStack(spacing: 0) {
            Picker("Details", selection: $model.selectedDetailTab) {
                ForEach(DetailTab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .trailing) {
                Button("Hide Details", systemImage: "chevron.down") { model.isDetailPaneUp = false }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Hide the details. A click on a torrent opens them again.")
                    .padding(.trailing, 12)
            }

            DetailTabContent()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }
}

private struct DetailTabContent: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.selectedDetailTab == .speed {
            SpeedTabView()   // the whole session's, so it needs no torrent
        } else if let torrent = model.selectedTorrent {
            switch model.selectedDetailTab {
            case .general: GeneralTabView(torrent: torrent)
            case .trackers: TrackersTabView(torrent: torrent)
            case .peers: PeersTabView(torrent: torrent)
            case .httpSources: HTTPSourcesTabView(torrent: torrent)
            case .content: ContentTabView()
            case .speed: EmptyView()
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
        .environment(AppModel.withSelection())
        .frame(width: 720, height: 320)
}
