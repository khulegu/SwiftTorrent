import SwiftUI

@main
struct qBittorrentSwiftApp: App {
    static let mainWindow = "main", creatorWindow = "creator", logWindow = "log", statisticsWindow = "statistics", setupWindow = "setup"
    static let aboutWindow = "about", licensesWindow = "licenses"

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var setup = Setup.shared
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
                .modifier(AfterSetup(setup: setup, model: model))
        }
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1180, height: 820)
        .commands { AppCommands(model: servers.current, servers: servers) }
        .opensAtLaunch(!setup.isNeeded)

        // The first launch: a few questions, before there is a main window.
        Window("Welcome to SwiftTorrent", id: Self.setupWindow) {
            SetupView(setup: setup).modifier(Lockable(model: model)).environment(model)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.center)
        .commandsRemoved()   // it is in the Help menu
        .opensAtLaunch(setup.isNeeded)

        Settings {
            SettingsView()
                .modifier(Lockable(model: model))
                .environment(model)
                .environment(servers)
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 760, height: 640)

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

        Window("About SwiftTorrent", id: Self.aboutWindow) { AboutView() }
            .windowStyle(.hiddenTitleBar)
            .windowResizability(.contentSize)
            .defaultPosition(.center)
            .commandsRemoved()   // it is in the app's menu
            .opensAtLaunch(false)

        Window("Licenses", id: Self.licensesWindow) { LicensesView() }
            .defaultSize(width: 780, height: 480)
            .commandsRemoved()   // it is in the Help menu
            .opensAtLaunch(false)

        MenuBarExtra(isInserted: Binding(get: { showMenuBarExtra && setup.showsMenuBarItem }, set: { if setup.showsMenuBarItem { showMenuBarExtra = $0 } })) {
            MenuBarPanel(model: servers.current, servers: servers)
        } label: {
            MenuBarExtraLabel(model: servers.current)
        }
        .menuBarExtraStyle(.window)
    }
}

private extension Scene {
    /// Which window comes first. Before macOS 15, and when a torrent file starts the app,
    /// it is the main one anyway; `AfterSetup` sees to that.
    func opensAtLaunch(_ opens: Bool) -> some Scene {
        if #available(macOS 15, *) {
            return defaultLaunchBehavior(opens ? .presented : .suppressed).restorationBehavior(opens ? .automatic : .disabled)
        } else {
            return self
        }
    }
}

/// On the main window. It goes away again while the setup is still there; after that it gets what was opened meanwhile.
private struct AfterSetup: ViewModifier {
    let setup: Setup
    let model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    func body(content: Content) -> some View {
        content.onAppear {
            if setup.isNeeded {
                Task { await sendAway() }
                return
            }
            let waiting = setup.takeWaiting()
            if !waiting.isEmpty { model.open(waiting) }
        }
    }

    /// A window can only be dismissed once it is on the screen, so until then nobody should see it.
    private func sendAway() async {
        for _ in 0..<100 {
            let window = NSApp.windows.first { $0.identifier?.rawValue == qBittorrentSwiftApp.mainWindow }
            window?.alphaValue = 0
            if let window, window.isVisible {
                dismissWindow(id: qBittorrentSwiftApp.mainWindow)
                window.alphaValue = 1
                break
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
        openWindow(id: qBittorrentSwiftApp.setupWindow)
    }
}
