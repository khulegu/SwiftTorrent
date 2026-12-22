import SwiftUI
import AppKit

struct SidebarView: View {
    var body: some View {
        VStack(spacing: 0) {
            ServerPicker()
            SidebarList()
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
    private var showsTags: Bool { !model.tagNames.isEmpty || model.sidebar.tag != .tagAll }
    private var showsTrackers: Bool { !trackerHosts.isEmpty || model.sidebar.tracker != .trackerAll }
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
                        .contextMenu { SidebarMenu(model: model, selection: .status(filter)).labelStyle(.titleAndIcon) }
                }
            }

            Section(isExpanded: $isCategoriesExpanded) {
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
                        .contextMenu { SidebarMenu(model: model, selection: .category(category.name), nestsCategories: nestsCategories, setCategoryPath: setCategoryPath).labelStyle(.titleAndIcon) }
                }
            } header: {
                AddingHeader(title: "Categories", help: "New Category…") { model.ask(.newCategory(for: [])) }
            }

            // A chosen tag can disappear, on a server for example. Its section stays, to choose another.
            if showsTags {
                Section(isExpanded: $isTagsExpanded) {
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
                            .contextMenu { SidebarMenu(model: model, selection: .tag(tag)).labelStyle(.titleAndIcon) }
                    }
                } header: {
                    AddingHeader(title: "Tags", help: "New Tag…") { model.ask(.newTag) }
                }
            }

            if showsTrackers {
                Section("Trackers", isExpanded: $isTrackersExpanded) {
                    row("antenna.radiowaves.left.and.right", "All", .trackerAll)
                    row("antenna.radiowaves.left.and.right.slash", "Without Trackers", .trackerless)
                    row("exclamationmark.triangle", "Tracker Errors", .trackerError)
                    ForEach(trackerHosts, id: \.self) { host in
                        SidebarRow(symbol: "antenna.radiowaves.left.and.right", label: host)
                            .badge(model.torrents.count { model.matches($0, .tracker(host)) })
                            .tag(SidebarSelection.tracker(host))
                            .contextMenu { SidebarMenu(model: model, selection: .tracker(host)).labelStyle(.titleAndIcon) }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .background(SidebarInput(count: order.count, choose: choose, move: move))
        .onAppear { shown = model.sidebar.rows }
        // For the changes that come from elsewhere, like a removed category or Show All Torrents.
        .onChange(of: model.sidebar.rows) { showChoices() }
    }

    private func showChoices() {
        RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { shown = model.sidebar.rows } }
    }

    private func choose(_ index: Int, isCommandClick: Bool) {
        let row = order[index]
        if isCommandClick, model.sidebar.rows.contains(row) { model.sidebar.clear(row) } else { model.sidebar.choose(row) }
        shown = model.sidebar.rows
    }

    private func move(_ step: Int) -> Int? {
        let before = model.sidebar.rows
        model.sidebar.move(by: step, in: order)
        shown = model.sidebar.rows
        return model.sidebar.rows.subtracting(before).first.flatMap(order.firstIndex)
    }

    /// Clicks and arrow keys go through `SidebarInput`. This is for the other ways to choose a row,
    /// like VoiceOver or typing its name. Then the list has selected one row, and gets the full set.
    private var selection: Binding<Set<SidebarSelection>> {
        Binding(get: { shown }, set: { selected in
            model.sidebar.apply(selected, isCommandClick: false)
            // The list ignores another answer while it handles this one.
            shown = selected
            showChoices()
        })
    }

    /// Every row of the open sections, from top to bottom.
    private var order: [SidebarSelection] {
        var rows: [SidebarSelection] = []
        if showsSearch { rows.append(.search) }
        if showsFeeds { rows.append(.rss) }
        if isStatusExpanded { rows += StatusFilter.allCases.map { .status($0) } }
        if isCategoriesExpanded { rows += [.categoryAll, .uncategorized] + model.categories.map { .category($0.name) } }
        if showsTags, isTagsExpanded { rows += [.tagAll, .untagged] + model.tagNames.map { .tag($0) } }
        if showsTrackers, isTrackersExpanded { rows += [.trackerAll, .trackerless, .trackerError] + trackerHosts.map { .tracker($0) } }
        return rows
    }

    private func row(_ symbol: String, _ label: String, _ selection: SidebarSelection) -> some View {
        SidebarRow(symbol: symbol, label: label)
            .badge(model.torrents.count { model.matches($0, selection) })
            .tag(selection)
            .contextMenu { SidebarMenu(model: model, selection: selection).labelStyle(.titleAndIcon) }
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

/// A section's title with a button to add something to it, visible under the pointer.
private struct AddingHeader: View {
    let title: String
    let help: String
    let add: () -> Void
    @State private var isUnderPointer = false

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Button(help, systemImage: "plus", action: add)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help(help)
                // Above the numbers of the rows.
                .padding(.trailing, 12)
                .opacity(isUnderPointer ? 1 : 0)
                // VoiceOver has no pointer.
                .accessibilityHidden(false)
        }
        .contentShape(.rect)
        .onHover { isUnderPointer = $0 }
    }
}

#Preview {
    let model = AppModel()
    SidebarView()
        .environment(model)
        .environment(Servers(local: model))
        .frame(width: 240, height: 520)
}
