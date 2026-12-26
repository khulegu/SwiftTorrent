import SwiftUI

/// The context menu of a sidebar row: first its torrents, then the row itself, and what removes
/// something at the end. Empty for a row without torrents that can't be changed.
struct SidebarMenu: View {
    let model: AppModel
    let selection: SidebarSelection
    var nestsCategories = false
    var setCategoryPath: (String) -> Void = { _ in }
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let torrents = model.torrents.filter { model.matches($0, selection) }
        let stopped = torrents.filter(\.state.isPaused), running = torrents.filter { !$0.state.isPaused }

        if !stopped.isEmpty { Button("Start \(count(stopped))", systemImage: "play") { model.start(ids(stopped)) } }
        if !running.isEmpty { Button("Stop \(count(running))", systemImage: "stop") { model.stop(ids(running)) } }
        if canBeChanged {
            if !torrents.isEmpty { Divider() }
            changes
        }
        if !torrents.isEmpty || canBeRemoved {
            if !torrents.isEmpty || canBeChanged { Divider() }
            if !torrents.isEmpty {
                Button("Remove \(count(torrents))…", systemImage: "trash", role: .destructive) { model.requestRemoval(ids(torrents)) }
            }
            removal
        }
    }

    private func ids(_ torrents: [Torrent]) -> Set<Torrent.ID> { Set(torrents.map(\.id)) }
    private func count(_ torrents: [Torrent]) -> String { torrents.count == 1 ? "1 Torrent" : "\(torrents.count) Torrents" }

    private var canBeChanged: Bool {
        switch selection {
        case .uncategorized, .category, .untagged, .tag: true
        default: false
        }
    }

    private var canBeRemoved: Bool {
        switch selection {
        case .uncategorized, .category, .untagged, .tag, .tracker: true
        default: false
        }
    }

    @ViewBuilder
    private var changes: some View {
        switch selection {
        case .uncategorized:
            Button("New Category…", systemImage: "folder.badge.plus") { model.ask(.newCategory(for: [])) }
            categorySettings
        case .category(let name):
            if nestsCategories { Button("New Subcategory…", systemImage: "folder.badge.plus") { model.ask(.newSubcategory(of: name)) } }
            Button("Change Icon…", systemImage: "face.smiling") { model.ask(.categoryIcon(name)) }
            Button("Set Save Path…", systemImage: Symbols.moveToFolder) { setCategoryPath(name) }
            if model.categoryPath(name) != nil {
                Button("Clear Save Path", systemImage: "folder.badge.minus") { model.setCategoryPath(name, path: "") }
            }
            categorySettings
        case .untagged:
            Button("New Tag…", systemImage: "tag") { model.ask(.newTag) }
            tagSettings
        case .tag(let name):
            Button("New Tag…", systemImage: "tag") { model.ask(.newTag) }
            Button("Rename Tag…", systemImage: "pencil") { model.ask(.renameTag(name)) }
            tagSettings
        default: EmptyView()
        }
    }

    private var categorySettings: some View { settings("Category Settings…", "Categories") }
    private var tagSettings: some View { settings("Tag Settings…", "Tags") }

    /// The settings are about this Mac.
    @ViewBuilder
    private func settings(_ title: String, _ section: String) -> some View {
        if !model.isRemote {
            Button(title, systemImage: "gearshape") { SettingsNavigator.shared.open(.categories, section: section); openSettings() }
        }
    }

    @ViewBuilder
    private var removal: some View {
        switch selection {
        case .uncategorized:
            Button("Remove Unused Categories", systemImage: "folder.badge.minus", role: .destructive) { model.deleteUnusedCategories() }
        case .category(let name):
            Button("Remove Category", systemImage: "folder.badge.minus", role: .destructive) { model.deleteCategory(name) }
        case .untagged:
            Button("Remove Unused Tags", systemImage: "tag.slash", role: .destructive) { model.deleteUnusedTags() }
        case .tag(let name):
            Button("Remove Tag", systemImage: "tag.slash", role: .destructive) { model.deleteTag(name) }
        case .tracker(let host):
            Button("Remove Tracker from All Torrents", systemImage: "antenna.radiowaves.left.and.right.slash", role: .destructive) { model.removeTracker(host: host) }
        default: EmptyView()
        }
    }
}
