import SwiftUI
import AppKit

struct SidebarView: View {
    var body: some View {
        VStack(spacing: 0) {
            ServerPicker()
            SidebarList()
            NewCategoryButton()
        }
    }
}

private struct SidebarList: View {
    @Environment(AppModel.self) private var model
    @AppStorage("sidebarStatus") private var isStatusExpanded = true
    @AppStorage("sidebarCategories") private var isCategoriesExpanded = true
    @AppStorage("sidebarTags") private var isTagsExpanded = true
    @AppStorage("useSubcategories") private var usesSubcategories = false
    @AppStorage("sidebarTrackers") private var isTrackersExpanded = true
    /// The highlighted rows: one in every section.
    @State private var shown = Set<SidebarSelection>()

    @AppStorage("showSearchTab") private var showsSearch = true
    @AppStorage("rssEnabled") private var showsRSS = true

    /// The feeds and their rules belong to this Mac.
    private var showsFeeds: Bool { showsRSS && !model.isRemote }
    private var nestsCategories: Bool { model.isRemote ? model.usesSubcategories : usesSubcategories }

    var body: some View {
        List(selection: selection) {
            if showsSearch || showsFeeds {
                Section("Discover") {
                    if showsSearch { SidebarRow(symbol: "magnifyingglass", label: "Search").tag(SidebarSelection.search) }
                    if showsFeeds {
                        SidebarRow(symbol: "dot.radiowaves.up.forward", label: "RSS").badge(model.rss.unread).tag(SidebarSelection.rss)
                    }
                }
            }

            Section("Status", isExpanded: $isStatusExpanded) {
                ForEach(StatusFilter.allCases) { filter in
                    SidebarRow(symbol: filter.symbol, label: filter.label)
                        .badge(model.count(for: filter))
                        .tag(SidebarSelection.status(filter))
                        .contextMenu { GroupActions(model: model, selection: .status(filter)) }
                }
            }

            Section("Categories", isExpanded: $isCategoriesExpanded) {
                row("folder", "All", .categoryAll)
                row("folder", "Uncategorized", .uncategorized)
                    .dropDestination(for: TorrentDrag.self) { items, _ in assign(items, "") }
                ForEach(model.categories, id: \.name) { category in
                    let depth = nestsCategories ? category.name.filter { $0 == "/" }.count : 0
                    SidebarRow(symbol: "circle.fill", label: depth > 0 ? String(category.name.split(separator: "/").last ?? "") : category.name,
                               dotColor: Self.categoryColor(category.name))
                        .padding(.leading, CGFloat(depth) * 14)
                        .badge(category.count)
                        .help(model.engine.categoryPath(category.name) ?? category.name)
                        .tag(SidebarSelection.category(category.name))
                        .dropDestination(for: TorrentDrag.self) { items, _ in assign(items, category.name) }
                        .contextMenu {
                            if nestsCategories { Button("New Subcategory…") { model.ask(.newSubcategory(of: category.name)) } }
                            Button("Set Save Path…") { setCategoryPath(category.name) }
                            if model.categoryPath(category.name) != nil {
                                Button("Clear Save Path") { model.setCategoryPath(category.name, path: "") }
                            }
                            Divider()
                            Button("Remove Category", role: .destructive) { model.deleteCategory(category.name) }
                            Button("Remove Unused Categories", role: .destructive) { model.deleteUnusedCategories() }
                            Divider()
                            GroupActions(model: model, selection: .category(category.name))
                        }
                }
            }

            // A chosen tag can disappear, on a server for example. Its section stays, to choose another.
            if !model.tagNames.isEmpty || model.sidebar.tag != .tagAll {
                Section("Tags", isExpanded: $isTagsExpanded) {
                    row("tag", "All", .tagAll)
                    row("tag.slash", "Untagged", .untagged)
                    ForEach(model.tagNames, id: \.self) { tag in
                        SidebarRow(symbol: "tag", label: tag)
                            .badge(model.torrents.count { $0.tags.contains(tag) })
                            .tag(SidebarSelection.tag(tag))
                            .dropDestination(for: TorrentDrag.self) { items, _ in
                                model.toggleTag(tag, on: Set(items.map(\.id)), enabled: true)
                                return true
                            }
                            .contextMenu {
                                Button("New Tag…") { model.ask(.newTag) }
                                Button("Remove Tag", role: .destructive) { model.deleteTag(tag) }
                                Button("Remove Unused Tags", role: .destructive) { model.deleteUnusedTags() }
                                Divider()
                                GroupActions(model: model, selection: .tag(tag))
                            }
                    }
                }
            }

            if !trackerHosts.isEmpty || model.sidebar.tracker != .trackerAll {
                Section("Trackers", isExpanded: $isTrackersExpanded) {
                    row("antenna.radiowaves.left.and.right", "All", .trackerAll)
                    row("antenna.radiowaves.left.and.right.slash", "Without Trackers", .trackerless)
                    row("exclamationmark.triangle", "Tracker Errors", .trackerError)
                    ForEach(trackerHosts, id: \.self) { host in
                        SidebarRow(symbol: "antenna.radiowaves.left.and.right", label: host)
                            .badge(model.torrents.count { model.matches($0, .tracker(host)) })
                            .tag(SidebarSelection.tracker(host))
                            .contextMenu {
                                Button("Remove Tracker from All Torrents", role: .destructive) { model.removeTracker(host: host) }
                                Divider()
                                GroupActions(model: model, selection: .tracker(host))
                            }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .onAppear { shown = model.sidebar.rows }
        // For the changes that come from elsewhere, like a removed category or Show All Torrents.
        .onChange(of: model.sidebar.rows) { showChoices() }
    }

    private func showChoices() {
        RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { shown = model.sidebar.rows } }
    }

    /// The list only knows one selection for all its sections, so every change goes through
    /// `SidebarState`, which keeps the choice of the other sections.
    private var selection: Binding<Set<SidebarSelection>> {
        Binding(get: { shown }, set: { selected in
            let event = NSApp.currentEvent
            switch event?.type == .keyDown ? event?.specialKey : nil {
            case .downArrow: model.sidebar.move(by: 1, in: order)
            case .upArrow: model.sidebar.move(by: -1, in: order)
            default: model.sidebar.apply(selected, isCommandClick: event?.modifierFlags.contains(.command) == true)
            }
            // The list ignores another answer while it handles a click, so it gets the full set after it.
            shown = selected
            showChoices()
        })
    }

    /// Every row that can be reached with the arrow keys, from top to bottom.
    private var order: [SidebarSelection] {
        var rows: [SidebarSelection] = []
        if showsSearch { rows.append(.search) }
        if showsFeeds { rows.append(.rss) }
        if isStatusExpanded { rows += StatusFilter.allCases.map { .status($0) } }
        if isCategoriesExpanded { rows += [.categoryAll, .uncategorized] + model.categories.map { .category($0.name) } }
        if isTagsExpanded { rows += [.tagAll, .untagged] + model.tagNames.map { .tag($0) } }
        if isTrackersExpanded { rows += [.trackerAll, .trackerless, .trackerError] + trackerHosts.map { .tracker($0) } }
        return rows
    }

    private func row(_ symbol: String, _ label: String, _ selection: SidebarSelection) -> some View {
        SidebarRow(symbol: symbol, label: label)
            .badge(model.torrents.count { model.matches($0, selection) })
            .tag(selection)
            .contextMenu { GroupActions(model: model, selection: selection) }
    }

    private func assign(_ items: [TorrentDrag], _ category: String) -> Bool {
        items.forEach { model.setCategory($0.id, category) }
        return true
    }

    /// A stable Finder-tag-style color per category name.
    static func categoryColor(_ name: String) -> Color {
        let palette: [Color] = [.red, .orange, .yellow, .green, .blue, .purple, .pink, .teal]
        var hash = 5381
        for byte in name.utf8 { hash = (hash &* 33) ^ Int(byte) }
        return palette[abs(hash) % palette.count]
    }

    private func setCategoryPath(_ name: String) {
        if model.isRemote { model.ask(.categoryPath(name)); return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Set"
        if let existing = model.categoryPath(name), !existing.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: existing)
        }
        if panel.runModal() == .OK, let url = panel.url { model.setCategoryPath(name, path: url.path) }
    }

    private var trackerHosts: [String] {
        let urls = model.torrents.flatMap { $0.trackers }
            .map(\.url)
            .filter { $0.hasPrefix("udp://") || $0.hasPrefix("http") }
        let hosts = urls.compactMap { URL(string: $0)?.host }
        return Array(Set(hosts)).sorted()
    }
}

/// Acts on every torrent in a sidebar row.
private struct GroupActions: View {
    let model: AppModel
    let selection: SidebarSelection

    var body: some View {
        Button("Start Torrents") { model.start(model.torrents(in: selection)) }
        Button("Stop Torrents") { model.stop(model.torrents(in: selection)) }
        Button("Remove Torrents…", role: .destructive) { model.requestRemoval(model.torrents(in: selection)) }
    }
}

private struct NewCategoryButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Menu {
            Button("New Category…") { model.ask(.newCategory(for: [])) }
            Button("New Tag…") { model.ask(.newTag) }
        } label: {
            Label("New Category", systemImage: "plus.circle")
        } primaryAction: {
            model.ask(.newCategory(for: []))
        }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
    }
}

#Preview {
    let model = AppModel()
    SidebarView()
        .environment(model)
        .environment(Servers(local: model))
        .frame(width: 240, height: 520)
}
