import SwiftUI

/// The menu bar. Everything the toolbar and the context menu can do is here too, with its
/// keyboard shortcut.
struct AppCommands: Commands {
    @Bindable var model: AppModel
    let servers: Servers
    @Environment(\.openWindow) private var openWindow
    @AppStorage(ListStyle.key) private var style = ListStyle.list

    var body: some Commands {
        let _ = MainWindow.open = showWindow
        CommandGroup(replacing: .appInfo) {
            Button("About SwiftTorrent", systemImage: "info.circle") { openWindow(id: SwiftTorrentApp.aboutWindow) }
            if Updates.shared.isAvailable {
                Button("Check for Updates…", systemImage: "arrow.triangle.2.circlepath") { Updates.shared.check() }
                    .disabled(!Updates.shared.canCheck)
            }
        }

        CommandGroup(replacing: .newItem) {
            Button("Open Torrent File…", systemImage: "doc.badge.plus") { showWindow(); model.chooseTorrentFiles() }
                .keyboardShortcut("o")
                .disabled(isLocked)
            Button("Add Torrent Link…", systemImage: "link") { showWindow(); model.addLink() }
                .keyboardShortcut("o", modifiers: [.command, .shift])
                .disabled(isLocked)
            Divider()
            Button("Create Torrent…", systemImage: "doc.badge.gearshape") { openWindow(id: SwiftTorrentApp.creatorWindow) }
                .keyboardShortcut("n")
            Divider()
            Button("Import from qBittorrent…", systemImage: "square.and.arrow.down.on.square") { showWindow(); model.showsImport = true }
                .disabled(model.isRemote || isLocked)
            Divider()
            Button("Lock SwiftTorrent", systemImage: "lock") { AppModel.shared.lock() }
                .keyboardShortcut("l", modifiers: [.command, .control])
                .disabled(!AppModel.isLockSet || isLocked)
        }

        CommandGroup(after: .textEditing) {
            Button("Find…", systemImage: "magnifyingglass") { showWindow(); model.isSearching = true }
                .keyboardShortcut("f")
            Toggle("Filter with Regular Expressions", isOn: $model.filtersWithRegex)
        }

        SidebarCommands()
        ToolbarCommands()

        CommandGroup(before: .sidebar) {
            if PosterStore.shared.isOn {
                Picker("View", selection: $style) {
                    ForEach(ListStyle.allCases) { Label("as \($0.label)", systemImage: $0.symbol).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                Divider()
            }
            GroupChoices(model: model, isMenuBar: true).disabled(style.shown == .posters)
            Divider()
            Toggle("Show Details", isOn: $model.showsDetails)
                .keyboardShortcut("i", modifiers: [.command, .option])
            Picker("Details", selection: $model.selectedDetailTab) {
                ForEach(Array(DetailTab.allCases.enumerated()), id: \.element) { index, tab in
                    Text(tab.rawValue).tag(tab)
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.command, .control])   // ⌘1 and so on are the servers
                }
            }
            .disabled(!model.showsDetails)
            Divider()
        }

        CommandMenu("Torrent") {
            Group {
                TorrentActions(model: model, summary: model.selectionSummary, isMenuBar: true)
                Divider()
                Button("Start All", systemImage: "play.circle") { model.startAll() }
                    .keyboardShortcut("r", modifiers: [.command, .option])
                Button("Stop All", systemImage: "stop.circle") { model.stopAll() }
                    .keyboardShortcut(".", modifiers: [.command, .option])
                Toggle("Alternative Speed Limits", systemImage: "tortoise", isOn: $model.alternativeSpeedLimits)
                    .keyboardShortcut("l", modifiers: [.command, .option])
                Toggle("Pause Session", systemImage: "pause.circle", isOn: $model.isSessionPaused).disabled(model.isRemote)
                Picker("When Downloads Finish", selection: $model.whenDone) {
                    ForEach(WhenDone.allCases) { Text($0.label).tag($0) }
                }
                .disabled(model.isRemote)
            }
            .disabled(isLocked)
        }

        CommandGroup(replacing: .help) {
            Button("Welcome to SwiftTorrent", systemImage: "hand.wave") {
                Setup.shared.startAgain()
                openWindow(id: SwiftTorrentApp.setupWindow)
            }
            .disabled(isLocked)
            Divider()
            Button("Licenses", systemImage: "doc.text") { openWindow(id: SwiftTorrentApp.licensesWindow) }
        }

        CommandMenu("Server") { ServerChoices(servers: servers).disabled(isLocked) }
    }

    /// Of this Mac's model, also when a server's torrents are shown.
    private var isLocked: Bool { AppModel.shared.isLocked }

    private func showWindow() { Setup.shared.finish(); openWindow(id: SwiftTorrentApp.mainWindow) }
}

/// "Use Groups" and "Group By", in the View menu and in the menu of the list's empty part, as in Finder.
struct GroupChoices: View {
    @Bindable var model: AppModel
    var isMenuBar = false

    var body: some View {
        Toggle("Use Groups", isOn: $model.usesGroups)
            .keyboardShortcut(isMenuBar ? KeyboardShortcut("0", modifiers: [.command, .control]) : nil)
        Picker("Group By", selection: $model.grouping) {
            Text(TorrentGrouping.none.label).tag(TorrentGrouping.none)
            Divider()
            ForEach(TorrentGrouping.allCases.dropFirst()) { Text($0.label).tag($0) }
        }
    }
}
