import SwiftUI

/// The commands for one or more torrents.
///
/// The context menu is short: what people do often, with icons, and only what can be done now.
/// The Torrent menu in the menu bar has every command, always in the same place, dimmed when it
/// can't be used. Shortcuts belong to the menu bar only: a context menu that repeats them would
/// register each one twice.
///
/// Since macOS 27 a menu hides its icons unless `labelStyle(.titleAndIcon)` asks for them. The
/// context menus do, for their own items and not for those in a submenu.
struct TorrentActions: View {
    let model: AppModel
    let summary: SelectionSummary
    var isMenuBar = false

    private var ids: Set<Torrent.ID> { summary.ids }
    private var isOne: Bool { ids.count == 1 }

    var body: some View {
        if isMenuBar { everything.disabled(summary.isEmpty) } else { contextMenu }
    }

    @ViewBuilder
    private var contextMenu: some View {
        if summary.canStart { start }
        if summary.canStop { stop }
        if isOne, !model.isRemote { showInFinder }
        if isOne, !model.isRemote, summary.isComplete { quickLook }
        Divider()
        category
        tags
        queue
        if isOne { rename }
        if isOne, summary.mayHavePoster { poster }
        move
        copy
        Divider()
        Menu("Options", systemImage: "slider.horizontal.3") { options }
        Menu("More", systemImage: "ellipsis.circle") {
            forceStart
            checks
            Divider()
            if isOne { edits }
            export
        }
        Divider()
        remove
    }

    @ViewBuilder
    private var everything: some View {
        start.disabled(!summary.canStart)
        stop.disabled(!summary.canStop)
        forceStart
        Divider()
        category
        tags
        queue
        Menu("Options", systemImage: "slider.horizontal.3") { options }
        Divider()
        showInFinder.disabled(model.isRemote)
        quickLook.disabled(model.isRemote || !summary.isComplete)
        move
        rename
        poster.disabled(!isOne || !summary.mayHavePoster)
        copy
        export
        Divider()
        edits
        Divider()
        checks
        Divider()
        remove
    }

    // MARK: Often

    private var start: some View {
        Button("Start", systemImage: "play") { model.start(ids) }.keyboardShortcut(shortcut("r"))
    }

    private var stop: some View {
        Button("Stop", systemImage: "stop") { model.stop(ids) }.keyboardShortcut(shortcut("."))
    }

    private var showInFinder: some View {
        Button("Show in Finder", systemImage: Symbols.finder) { single(model.showInFinder) }
            .keyboardShortcut(shortcut("r", [.command, .shift]))
    }

    private var quickLook: some View {
        Button("Quick Look", systemImage: "eye") { model.quickLook(ids) }.keyboardShortcut(shortcut("y"))
    }

    private var poster: some View {
        Button("Choose Poster…", systemImage: "photo") { single { model.ask(.poster($0)) } }
    }

    private var category: some View { CategoryMenu(model: model, summary: summary) }

    private var tags: some View {
        Menu("Tags", systemImage: "tag") {
            ForEach(model.tagNames, id: \.self) { tag in
                Toggle(tag, isOn: Binding(get: { summary.tags.contains(tag) },
                                          set: { model.toggleTag(tag, on: ids, enabled: $0) }))
            }
            Divider()
            Button("Add Tag…") { model.ask(.addTag(to: ids)) }
            if !summary.tags.isEmpty {
                Button("Remove All Tags") { model.removeAllTags(from: ids) }
            }
        }
    }

    private var queue: some View {
        Menu("Queue", systemImage: "list.number") {
            Button("Move to Top", systemImage: "arrow.up.to.line") { model.queueMove(ids, .top) }
                .keyboardShortcut(shortcut(.upArrow, [.command, .option, .shift]))
            Button("Move Up", systemImage: "arrow.up") { model.queueMove(ids, .up) }
                .keyboardShortcut(shortcut(.upArrow, [.command, .option]))
            Button("Move Down", systemImage: "arrow.down") { model.queueMove(ids, .down) }
                .keyboardShortcut(shortcut(.downArrow, [.command, .option]))
            Button("Move to Bottom", systemImage: "arrow.down.to.line") { model.queueMove(ids, .bottom) }
                .keyboardShortcut(shortcut(.downArrow, [.command, .option, .shift]))
        }
    }

    private var rename: some View {
        Button("Rename…", systemImage: "pencil") { single { model.ask(.rename($0)) } }
    }

    private var move: some View {
        Button("Move To…", systemImage: Symbols.moveToFolder) { single { model.chooseLocation(ids, primary: $0) } }
    }

    private var copy: some View {
        Menu("Copy", systemImage: "doc.on.doc") {
            Button("Name") { model.copy(ids, \.name) }
            Button(isOne ? "Magnet Link" : "Magnet Links") { model.copyMagnetLinks(ids) }
                .keyboardShortcut(shortcut("c", [.command, .shift]))
            Button("Content Path") { model.copy(ids, \.contentPath) }
            Button("Comment") { model.copy(ids, \.comment) }
            Divider()
            Button("Info Hash v1") { model.copy(ids, \.infoHashV1) }
            Button("Info Hash v2") { model.copy(ids, \.infoHashV2) }
            Button("Torrent ID") { model.copy(ids, \.hash) }
        }
    }

    private var remove: some View {
        Button(ids.count > 1 ? "Remove \(ids.count) Torrents…" : "Remove…", systemImage: "trash", role: .destructive) {
            if !isMenuBar || !Self.keyWasForText() { model.requestRemoval(ids) }
        }
        .keyboardShortcut(shortcut(.delete))
    }

    /// The menu bar gets ⌘⌫ before a text field does, and there it deletes the text before the cursor.
    /// In other windows and dialogs without a text field it does nothing.
    private static func keyWasForText() -> Bool {
        // Not Return on the command in the open menu, which is a key too.
        guard let event = NSApp.currentEvent, event.type == .keyDown, event.keyCode == 51, event.modifierFlags.contains(.command) else { return false }
        // The list isn't on screen, so nobody sees what is selected there.
        guard let window = NSApp.keyWindow else { return true }
        if let text = window.firstResponder as? NSTextView, text.isEditable {
            text.deleteToBeginningOfLine(nil)
            return true
        }
        return window.identifier?.rawValue != qBittorrentSwiftApp.mainWindow
    }

    // MARK: Sometimes

    @ViewBuilder
    private var options: some View {
        Button("Speed and Share Limits…") { model.ask(.limits(ids)) }
        Divider()
        Toggle("Automatic Torrent Management", isOn: Binding(
            get: { summary.isAutoManaged },
            set: { on in ids.forEach { model.engine.setAutoManaged($0, enabled: on) } }))
        if isMenuBar || !summary.isComplete {
            Toggle("Download in Sequential Order", isOn: Binding(
                get: { summary.isSequential },
                set: { on in ids.forEach { model.setSequential($0, enabled: on) } }))
            Toggle("Download First and Last Pieces First", isOn: Binding(
                get: { summary.isFirstLastPiece },
                set: { on in ids.forEach { model.setFirstLastPiece($0, enabled: on) } }))
        }
        if isMenuBar || summary.isComplete {
            Toggle("Super Seeding", isOn: Binding(
                get: { summary.isSuperSeeding },
                set: { on in ids.forEach { model.engine.setSuperSeeding($0, enabled: on) } }))
                .disabled(!summary.isComplete)
        }
        let canChooseDiscovery = !summary.isPrivate && !model.isRemote
        if isMenuBar || canChooseDiscovery {
            Divider()
            Text("Find Peers With")
            Group {
                discovery("DHT", \.usesDHT, \.usesDHT)
                discovery("Peer Exchange", \.usesPeX, \.usesPeX)
                discovery("Local Peer Discovery", \.usesLSD, \.usesLSD)
            }
            .disabled(!canChooseDiscovery)
        }
    }

    private var forceStart: some View {
        Button("Force Start", systemImage: "forward") { ids.forEach(model.forceStart) }
    }

    @ViewBuilder
    private var checks: some View {
        Button("Force Recheck", systemImage: Symbols.recheck) { ids.forEach(model.forceRecheck) }
        Button("Force Reannounce", systemImage: "antenna.radiowaves.left.and.right") { ids.forEach(model.forceReannounce) }
    }

    @ViewBuilder
    private var edits: some View {
        Button("Rename Files…", systemImage: "character.cursor.ibeam") { single { model.ask(.renameFiles($0)) } }
        Button("Edit Trackers…", systemImage: "list.bullet") { single { model.ask(.editTrackers($0)) } }
        Button("Edit Comment…", systemImage: "text.bubble") { single { model.ask(.comment($0)) } }
    }

    private var export: some View {
        Button(isOne ? "Export Torrent File…" : "Export Torrent Files…", systemImage: "square.and.arrow.up") { model.chooseExport(ids) }
    }

    // MARK: Helpers

    private func discovery(_ title: String, _ state: KeyPath<SelectionSummary, Bool>, _ own: WritableKeyPath<Torrent, Bool>) -> some View {
        Toggle(title, isOn: Binding(get: { summary[keyPath: state] }, set: { on in
            // The other two stay as each torrent has them.
            for var torrent in model.torrents where ids.contains(torrent.id) {
                torrent[keyPath: own] = on
                model.engine.setDiscovery(torrent.id, dht: torrent.usesDHT, pex: torrent.usesPeX, lsd: torrent.usesLSD)
            }
        }))
    }

    private func single(_ action: (Torrent.ID) -> Void) {
        if let id = summary.primary { action(id) }
    }

    private func shortcut(_ key: KeyEquivalent, _ modifiers: EventModifiers = .command) -> KeyboardShortcut? {
        isMenuBar ? KeyboardShortcut(key, modifiers: modifiers) : nil
    }
}

struct CategoryMenu: View {
    let model: AppModel
    let summary: SelectionSummary

    var body: some View {
        let ids = summary.ids
        Menu("Category", systemImage: "folder") {
            Group {
                Toggle(isOn: Binding(get: { summary.category.isEmpty }, set: { _ in ids.forEach { model.setCategory($0, "") } })) { Label("None", image: Symbols.noCategory) }
                ForEach(model.categoryNames, id: \.self) { name in
                    Toggle(isOn: Binding(get: { summary.category == name }, set: { _ in ids.forEach { model.setCategory($0, name) } })) { CategoryLabel(name: name) }
                }
                Divider()
                Button("New Category…", systemImage: "plus") { model.ask(.newCategory(for: ids)) }
            }
            // A submenu has to ask for its icons itself.
            .labelStyle(.titleAndIcon)
        }
    }
}
