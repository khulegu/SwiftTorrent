import SwiftUI

@main
struct qBittorrentSwiftApp: App {
    static let mainWindow = "main", creatorWindow = "creator", logWindow = "log", statisticsWindow = "statistics"

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    /// This Mac's own session. Settings and the log are always about it.
    @State private var model = AppModel.shared
    @State private var servers = Servers.shared
    @AppStorage("showMenuBarExtra") private var showMenuBarExtra = true

    var body: some Scene {
        // One window: it shows the one session, and links opened in a browser belong in it.
        Window("SwiftTorrent", id: Self.mainWindow) {
            ContentView()
                // Another computer's torrents are a new window content, not a change to this one.
                .id(ObjectIdentifier(servers.current))
                .modifier(ServerDialogs(servers: servers))
                .modifier(Lockable(model: model))
                .environment(servers.current)
                .environment(servers)
                .frame(minWidth: 900, minHeight: 600)
        }
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1180, height: 820)
        .commands { AppCommands(model: servers.current, servers: servers) }

        Settings {
            SettingsView()
                .modifier(Lockable(model: model))
                .environment(model)
        }

        Window("Create Torrent", id: Self.creatorWindow) {
            CreatorView().modifier(Lockable(model: model)).environment(model)
        }
        .windowResizability(.contentSize)

        Window("Execution Log", id: Self.logWindow) {
            LogView().modifier(Lockable(model: model)).environment(model)
        }
        .defaultSize(width: 760, height: 420)

        Window("Statistics", id: Self.statisticsWindow) {
            StatisticsView().modifier(Lockable(model: model)).environment(servers.current)
        }
        .windowResizability(.contentSize)

        MenuBarExtra(isInserted: $showMenuBarExtra) {
            MenuBarPanel(model: servers.current, servers: servers)
        } label: {
            MenuBarExtraLabel(model: servers.current)
        }
        .menuBarExtraStyle(.window)
    }
}
