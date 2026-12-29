import CoreSpotlight
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        @Bindable var model = model

        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 320)
        } detail: {
            MainPane()
            .background(SearchFieldHint(isEmpty: model.searchText.isEmpty))
            .modifier(ListTitle())
        }
        .toolbar(id: "main") { MainToolbar(model: model) }
        .searchable(text: $model.searchText, isPresented: $model.isSearching, placement: .toolbar, prompt: "Find")
        .searchScopes($model.filterField, activation: .onSearchPresentation) {
            ForEach(FilterField.allCases) { Text($0.rawValue).tag($0) }
        }
        .onPasteCommand(of: [UTType.plainText, UTType.url]) { _ in model.paste() }
        .onOpenURL { if Setup.shared.isNeeded { Setup.shared.open($0) } else { model.openTogether([$0]) } }
        // Before macOS 15; later ones use OpenTorrentIntent.
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            guard let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String else { return }
            Task { try? await AppModel.showFromSpotlight(id) }
        }
        .modifier(TorrentPrompts(model: model))
        .onAppear {
            let environment = ProcessInfo.processInfo.environment
            if let page = environment["QBT_OPEN_SETTINGS"] { SettingsNavigator.shared.open(SettingsPage(rawValue: page) ?? .general); Task { openSettings() } }
            if let file = environment["QBT_ADD_FILE"] { model.open([URL(fileURLWithPath: file)]) }
        }
    }
}

/// "Movies", and below it "19 torrents, 2 downloading", or "Searching for “sintel”, 1 torrent". Apart, because the numbers change often.
private struct ListTitle: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .navigationTitle(model.sidebar.title)
            .navigationSubtitle([model.remote?.server.displayName, model.listFacts].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ": "))
    }
}

private extension View {
    /// New for each computer, because this view holds on to the torrents it was made for. The rest of the window
    /// stays and shows the other torrents: making all of it again takes about three times as long.
    func isNew(for model: AppModel) -> some View { id(ObjectIdentifier(model)) }
}

/// What the sidebar chose: the torrents, or the search or RSS page in their place.
private struct MainPane: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

        switch model.sidebar.page {
        case .rss where !model.isRemote: aboveStatusBar(RSSView().isNew(for: model))
        case .search: aboveStatusBar(SearchView().isNew(for: model))
        default:
            BottomPane(isOpen: $model.isDetailPaneUp, hasContent: !model.selectionSummary.isEmpty) { TorrentListPane() } pane: { DetailPanelView().isNew(for: model) }
                // The list goes on under the blur, and its last line can be scrolled above it.
                .safeAreaInset(edge: .bottom, spacing: 0) { StatusBarView() }
        }
    }

    /// These have split views, which run under an inset, and the bar would hide their last line.
    private func aboveStatusBar(_ page: some View) -> some View {
        VStack(spacing: 0) {
            if model.waitingCount > 0 { ConnectionBanner() }
            page.frame(maxWidth: .infinity, maxHeight: .infinity)
                // The sidebar can remove torrents from here too.
                .modifier(RemovalToast())
            StatusBarView()
        }
    }
}

/// The torrent list with everything that can be dropped on it or shown instead of it.
private struct TorrentListPane: View {
    @Environment(AppModel.self) private var model
    @State private var isDropTarget = false
    @AppStorage(ListStyle.key) private var style = ListStyle.list
    @AppStorage(TableLook.key) private var tableLook = TableLook.expanded

    var body: some View {
        ZStack {
            switch style.shown {
            // A new view for each look: one that gets other columns later forgets how wide they were.
            case .list: TorrentTableView(look: tableLook).id(tableLook)
            case .posters: PosterWall()
            }
        }
            .modifier(TorrentPreview())
            .safeAreaInset(edge: .top, spacing: 0) { ConnectionBanner() }
            .overlay { TorrentListPlaceholder() }
            .modifier(RemovalToast())
            .overlay {
                if isDropTarget {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.accentColor, lineWidth: 3)
                        .padding(2)
                        .allowsHitTesting(false)
                }
            }
            .dropDestination(for: URL.self) { urls, _ in model.open(urls) } isTargeted: { isDropTarget = $0 }
    }
}

private struct TorrentListPlaceholder: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let server = model.remote?.server, model.torrents.isEmpty, model.connection != .connected {
            switch model.connection {
            case .failed(let error):
                ContentUnavailableView {
                    Label("Can\u{2019}t Connect to \(server.displayName)", systemImage: server.symbol)
                } description: {
                    Text(error.localizedDescription)
                } actions: {
                    ConnectionButtons(error: error)
                }
            default:
                ContentUnavailableView {
                    Label("Connecting to \(server.displayName)…", systemImage: server.symbol)
                } actions: {
                    ProgressView().controlSize(.small)
                }
            }
        } else if model.torrents.isEmpty {
            ContentUnavailableView {
                Label("No Torrents", systemImage: "arrow.down.circle")
            } description: {
                Text("Drop a torrent file here, or paste a magnet link.")
            } actions: {
                Button("Open Torrent File…") { model.chooseTorrentFiles() }
                Button("Add Torrent Link…") { model.addLink() }
                if QBittorrentLibrary.exists, !model.isRemote { Button("Import from qBittorrent…") { model.showsImport = true } }
            }
        } else if model.filteredTorrents.isEmpty {
            if model.searchText.isEmpty {
                ContentUnavailableView {
                    Label("No Torrents in \u{201C}\(model.sidebar.title)\u{201D}", systemImage: "line.3.horizontal.decrease.circle")
                } actions: {
                    Button("Show All Torrents") { model.sidebar.showAll() }
                }
            } else {
                ContentUnavailableView.search(text: model.searchText)
            }
        }
    }
}

/// The dialog of a server belongs to the window, whichever computer's torrents it shows.
struct ServerDialogs: ViewModifier {
    @Bindable var servers: Servers

    func body(content: Content) -> some View {
        content
            .sheet(item: $servers.draft) { ServerSheet(server: $0).environment(servers) }
    }
}

#Preview {
    let model = AppModel()
    ContentView()
        .environment(model)
        .environment(Servers(local: model))
        .frame(width: 1100, height: 720)
}
