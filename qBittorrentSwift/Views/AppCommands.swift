import SwiftUI

/// The menu bar. Everything the toolbar and the context menu can do is here too, with its
/// keyboard shortcut.
struct AppCommands: Commands {
    @Bindable var model: AppModel
    let servers: Servers
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About SwiftTorrent", systemImage: "info.circle") { AboutPanel.show() }
            if Updates.shared.isAvailable {
                Button("Check for Updates…", systemImage: "arrow.triangle.2.circlepath") { Updates.shared.check() }
                    .disabled(!Updates.shared.canCheck)
            }
        }

        CommandGroup(replacing: .newItem) {
            Button("Open Torrent File…", systemImage: "doc.badge.plus") { showWindow(); model.chooseTorrentFiles() }
                .keyboardShortcut("o")
            Button("Add Torrent Link…", systemImage: "link") { showWindow(); model.addLink() }
                .keyboardShortcut("o", modifiers: [.command, .shift])
            Divider()
            Button("Create Torrent…", systemImage: "doc.badge.gearshape") { openWindow(id: qBittorrentSwiftApp.creatorWindow) }
                .keyboardShortcut("n")
            Divider()
            Button("Import from qBittorrent…", systemImage: "square.and.arrow.down.on.square") { showWindow(); model.showsImport = true }
                .disabled(model.isRemote)
            Divider()
            Button("Lock SwiftTorrent", systemImage: "lock") { AppModel.shared.lock() }
                .keyboardShortcut("l", modifiers: [.command, .control])
                .disabled(!AppModel.isLockSet || AppModel.shared.isLocked)
        }

        CommandGroup(after: .textEditing) {
            Button("Filter Torrents", systemImage: "magnifyingglass") { showWindow(); model.isSearching = true }
                .keyboardShortcut("f")
            Toggle("Filter with Regular Expressions", isOn: $model.filtersWithRegex)
        }

        SidebarCommands()
        ToolbarCommands()

        CommandGroup(before: .sidebar) {
            Toggle("Show Details", isOn: $model.showsDetailPanel)
                .keyboardShortcut("i", modifiers: [.command, .option])
            Picker("Details", selection: $model.selectedDetailTab) {
                ForEach(Array(DetailTab.allCases.enumerated()), id: \.element) { index, tab in
                    Text(tab.rawValue).tag(tab)
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
                }
            }
            .disabled(!model.showsDetailPanel)
            Divider()
        }

        CommandMenu("Torrent") {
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

        CommandMenu("Server") { ServerChoices(servers: servers, isMenuBar: true) }
    }

    private func showWindow() { openWindow(id: qBittorrentSwiftApp.mainWindow) }
}

/// The commands for a group of torrents: the Torrent menu and the list's context menu.
struct TorrentActions: View {
    let model: AppModel
    let summary: SelectionSummary
    /// Shortcuts belong to the menu bar only; a context menu that repeats them would register
    /// each one twice.
    var isMenuBar = false

    private var ids: Set<Torrent.ID> { summary.ids }

    var body: some View {
        Group {
            Button("Start", systemImage: "play") { model.start(ids) }
                .keyboardShortcut(shortcut("r"))
                .disabled(!summary.canStart)
            Button("Stop", systemImage: "stop") { model.stop(ids) }
                .keyboardShortcut(shortcut("."))
                .disabled(!summary.canStop)
            Button("Force Start", systemImage: "forward") { ids.forEach(model.forceStart) }
            Divider()
            Button("Force Recheck", systemImage: "checkmark.arrow.trianglehead.counterclockwise") { ids.forEach(model.forceRecheck) }
            Button("Force Reannounce", systemImage: "antenna.radiowaves.left.and.right") { ids.forEach(model.forceReannounce) }
            Menu("Queue", systemImage: "list.number") {
                Button("Move to Top") { model.queueMove(ids, .top) }
                    .keyboardShortcut(shortcut(.upArrow, [.command, .option, .shift]))
                Button("Move Up") { model.queueMove(ids, .up) }
                    .keyboardShortcut(shortcut(.upArrow, [.command, .option]))
                Button("Move Down") { model.queueMove(ids, .down) }
                    .keyboardShortcut(shortcut(.downArrow, [.command, .option]))
                Button("Move to Bottom") { model.queueMove(ids, .bottom) }
                    .keyboardShortcut(shortcut(.downArrow, [.command, .option, .shift]))
            }
            Divider()
            settings
            Divider()
            files
            Divider()
            Button(ids.count > 1 ? "Remove \(ids.count) Torrents…" : "Remove…", systemImage: "trash", role: .destructive) {
                model.requestRemoval(ids)
            }
            .keyboardShortcut(shortcut(.delete))
        }
        .disabled(summary.isEmpty)
    }

    @ViewBuilder
    private var settings: some View {
        Menu("Category", systemImage: "folder") {
            choice("None", isOn: summary.category.isEmpty) { ids.forEach { model.setCategory($0, "") } }
            Divider()
            ForEach(model.categoryNames, id: \.self) { name in
                choice(name, isOn: summary.category == name) { ids.forEach { model.setCategory($0, name) } }
            }
            Divider()
            Button("New Category…") { model.ask(.newCategory(for: ids)) }
        }
        Toggle("Automatic Torrent Management", isOn: Binding(
            get: { summary.isAutoManaged },
            set: { on in ids.forEach { model.engine.setAutoManaged($0, enabled: on) } }))
        Menu("Tags", systemImage: "tag") {
            ForEach(model.tagNames, id: \.self) { tag in
                Toggle(tag, isOn: Binding(get: { summary.tags.contains(tag) },
                                          set: { model.toggleTag(tag, on: ids, enabled: $0) }))
            }
            Divider()
            Button("Add Tag…") { model.ask(.addTag(to: ids)) }
            Button("Remove All") { model.tagNames.forEach { model.toggleTag($0, on: ids, enabled: false) } }.disabled(summary.tags.isEmpty)
        }
        Toggle("Download in Sequential Order", isOn: Binding(
            get: { summary.isSequential },
            set: { on in ids.forEach { model.setSequential($0, enabled: on) } }))
        Toggle("Download First and Last Pieces First", isOn: Binding(
            get: { summary.isFirstLastPiece },
            set: { on in ids.forEach { model.setFirstLastPiece($0, enabled: on) } }))
        if summary.isComplete {
            Toggle("Super Seeding", isOn: Binding(
                get: { summary.isSuperSeeding },
                set: { on in ids.forEach { model.engine.setSuperSeeding($0, enabled: on) } }))
        }
        Menu("Find Peers With", systemImage: "person.2") {
            discovery("DHT", \.usesDHT) { ($0, summary.usesPeX, summary.usesLSD) }
            discovery("Peer Exchange", \.usesPeX) { (summary.usesDHT, $0, summary.usesLSD) }
            discovery("Local Peer Discovery", \.usesLSD) { (summary.usesDHT, summary.usesPeX, $0) }
        }
        .disabled(summary.isPrivate || model.isRemote)
        Button("Limits…", systemImage: "gauge.with.dots.needle.33percent") { model.ask(.limits(ids)) }
    }

    @ViewBuilder
    private var files: some View {
        Button("Show in Finder", systemImage: "finder") { single(model.showInFinder) }
            .keyboardShortcut(shortcut("r", [.command, .shift]))
            .disabled(model.isRemote)
        Button("Move To…", systemImage: "arrow.right.folder") { single { model.chooseLocation(ids, primary: $0) } }
        Button("Rename…", systemImage: "pencil") { single { model.ask(.rename($0)) } }
        Button("Rename Files…") { single { model.ask(.renameFiles($0)) } }
        Button("Edit Trackers…") { single { model.ask(.editTrackers($0)) } }
        Button("Edit Comment…") { single { model.ask(.comment($0)) } }
        Menu("Copy", systemImage: "doc.on.doc") {
            Button("Name") { model.copy(ids, \.name) }
            Button(ids.count > 1 ? "Magnet Links" : "Magnet Link") { model.copyMagnetLinks(ids) }
                .keyboardShortcut(shortcut("c", [.command, .shift]))
            Button("Info Hash v1") { model.copy(ids, \.infoHashV1) }
            Button("Info Hash v2") { model.copy(ids, \.infoHashV2) }
            Button("Torrent ID") { model.copy(ids, \.hash) }
            Button("Comment") { model.copy(ids, \.comment) }
            Button("Content Path") { model.copy(ids, \.contentPath) }
        }
        Button(ids.count > 1 ? "Export Torrent Files…" : "Export Torrent File…", systemImage: "square.and.arrow.up") { model.chooseExport(ids) }
    }

    private func discovery(_ title: String, _ state: KeyPath<SelectionSummary, Bool>, _ change: @escaping (Bool) -> (Bool, Bool, Bool)) -> some View {
        Toggle(title, isOn: Binding(get: { summary[keyPath: state] }, set: { on in
            let (dht, pex, lsd) = change(on)
            ids.forEach { model.engine.setDiscovery($0, dht: dht, pex: pex, lsd: lsd) }
        }))
    }

    private func choice(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Toggle(title, isOn: Binding(get: { isOn }, set: { _ in action() }))
    }

    private func single(_ action: (Torrent.ID) -> Void) {
        if let id = summary.primary { action(id) }
    }

    private func shortcut(_ key: KeyEquivalent, _ modifiers: EventModifiers = .command) -> KeyboardShortcut? {
        isMenuBar ? KeyboardShortcut(key, modifiers: modifiers) : nil
    }
}
