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
    @AppStorage("sidebarStatuses") private var statuses = ShownStatuses()
    @AppStorage("sidebarMoreStatuses") private var showsMoreStatuses = false
    @State private var isEditingStatuses = false
    @AppStorage("sidebarCategories") private var isCategoriesExpanded = true
    @AppStorage("sidebarTags") private var isTagsExpanded = true
    @AppStorage("useSubcategories") private var usesSubcategories = false
    @AppStorage("sidebarTrackers") private var isTrackersExpanded = true
    /// The highlighted rows: the filters that are on, or All.
    @State private var shown = Set<SidebarSelection>()

    @AppStorage("showSearchTab") private var showsSearch = true
    @AppStorage("rssEnabled") private var showsRSS = true

    /// The feeds and their rules belong to this Mac.
    private var showsFeeds: Bool { showsRSS && !model.isRemote }
    @AppStorage(StatusIconStyle.key) private var statusIcons = StatusIconStyle.signs
    /// Without tags there is only the title, with the button to make one. A chosen tag can disappear,
    /// on a server for example. Then the rows stay, to choose another.
    private var showsTags: Bool { !model.tagNames.isEmpty || model.sidebar.tag != nil }
    private var showsTrackers: Bool { !model.counts.trackerHosts.isEmpty || model.sidebar.tracker != nil }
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

            Section(isExpanded: $isStatusExpanded) {
                ForEach(statusLines, id: \.self) { line in
                    switch line {
                    case .row(.status(let filter)): statusRow(filter)
                    case .check(let filter):
                        Toggle(filter.label, isOn: Binding(get: { statuses.contains(filter) }, set: { _ in statuses.toggle(filter) }))
                            .disabled(filter == .all)
                    default:
                        Button { showsMoreStatuses.toggle() } label: {
                            Label(showsMoreStatuses ? "Less" : "More", systemImage: showsMoreStatuses ? "chevron.down" : "chevron.right")
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
            } header: {
                HoverHeader(title: "Status", isAlwaysShown: isEditingStatuses) {
                    Button(isEditingStatuses ? "Done" : "Edit") { editStatuses(!isEditingStatuses) }
                        .help(isEditingStatuses ? "" : "Choose the statuses that always show")
                }
            }

            Section(isExpanded: $isCategoriesExpanded) {
                row(Symbols.noCategory, "Uncategorized", .uncategorized)
                    .dropDestination(for: TorrentDrag.self) { items, _ in assign(items, "") }
                ForEach(model.categoryNames, id: \.self) { category in
                    let depth = nestsCategories ? category.filter { $0 == "/" }.count : 0
                    SidebarRow(symbol: CategoryIcons.shared[category].symbol, label: depth > 0 ? String(category.split(separator: "/").last ?? "") : category,
                               tint: CategoryIcon.color(of: category))
                        .padding(.leading, CGFloat(depth) * 14)
                        .badge(model.counts[.category(category)])
                        .help(model.engine.categoryPath(category) ?? category)
                        .tag(SidebarSelection.category(category))
                        .dropDestination(for: TorrentDrag.self) { items, _ in assign(items, category) }
                        .contextMenu { SidebarMenu(model: model, selection: .category(category), nestsCategories: nestsCategories, setCategoryPath: setCategoryPath).labelStyle(.titleAndIcon) }
                }
            } header: {
                AddingHeader(title: "Categories", help: "New Category…") { model.ask(.newCategory(for: [])) }
            }

            Section(isExpanded: $isTagsExpanded) {
                if showsTags {
                    row("tag.slash", "Untagged", .untagged)
                    ForEach(model.tagNames, id: \.self) { tag in
                        SidebarRow(symbol: "tag", label: tag)
                            .badge(model.counts[.tag(tag)])
                            .tag(SidebarSelection.tag(tag))
                            .dropDestination(for: TorrentDrag.self) { items, _ in
                                model.toggleTag(tag, on: Set(items.map(\.id)), enabled: true)
                                return true
                            }
                            .contextMenu { SidebarMenu(model: model, selection: .tag(tag)).labelStyle(.titleAndIcon) }
                    }
                }
            } header: {
                AddingHeader(title: "Tags", help: "New Tag…") { model.ask(.newTag) }
            }

            if showsTrackers {
                Section(isExpanded: $isTrackersExpanded) {
                    row("antenna.radiowaves.left.and.right.slash", "Without Trackers", .trackerless)
                    row("exclamationmark.triangle", "Tracker Errors", .trackerError)
                    ForEach(model.counts.trackerHosts, id: \.self) { host in
                        SidebarRow(symbol: "antenna.radiowaves.left.and.right", label: host)
                            .badge(model.counts[.tracker(host)])
                            .tag(SidebarSelection.tracker(host))
                            .contextMenu { SidebarMenu(model: model, selection: .tracker(host)).labelStyle(.titleAndIcon) }
                    }
                } header: {
                    HoverHeader(title: "Trackers") {}
                }
            }
        }
        .listStyle(.sidebar)
        .background(SidebarInput(count: lines.count, choose: choose, move: move))
        .onAppear { shown = model.sidebar.rows }
        // For the changes that come from elsewhere, like a removed category or Show All Torrents.
        .onChange(of: model.sidebar.rows) { showChoices() }
    }

    private func showChoices() {
        RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { shown = model.sidebar.rows } }
    }

    private func statusRow(_ filter: StatusFilter) -> some View {
        let count = model.counts[.status(filter)], isAlarm = filter == .errored && count > 0
        return SidebarRow(symbol: filter.symbol, label: filter.label, sign: statusIcons == .signs ? filter.sign : nil, isAlarm: isAlarm)
            .badge(isAlarm ? Text(count, format: .number).foregroundStyle(QB.error) : Text(count, format: .number))
            .tag(SidebarSelection.status(filter))
            .contextMenu {
                Group {
                    SidebarMenu(model: model, selection: .status(filter))
                    Divider()
                    Button("Choose Statuses", systemImage: "checklist") { editStatuses(true) }
                }
                .labelStyle(.titleAndIcon)
            }
    }

    private func editStatuses(_ isOn: Bool) {
        if isOn { isStatusExpanded = true }
        isEditingStatuses = isOn
    }

    private func choose(_ index: Int, isCommandClick: Bool) {
        let row: SidebarSelection
        switch lines[index] {
        case .row(let chosen): row = chosen
        case .more: showsMoreStatuses.toggle(); return
        case .check(let filter): statuses.toggle(filter); return
        }
        // A second click takes a filter off. The search and RSS pages stay, unless Command is down.
        if model.sidebar.rows.contains(row), isCommandClick || row.group != .page { model.sidebar.clear(row) } else { model.sidebar.choose(row) }
        shown = model.sidebar.rows
    }

    private func move(_ step: Int) -> Int? {
        let before = model.sidebar.rows
        model.sidebar.move(by: step, in: lines.compactMap { if case .row(let row) = $0 { row } else { nil } })
        shown = model.sidebar.rows
        return model.sidebar.rows.subtracting(before).first.flatMap { lines.firstIndex(of: .row($0)) }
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

    /// What a line of the sidebar is.
    private enum Line: Hashable { case row(SidebarSelection), more, check(StatusFilter) }

    /// The statuses you chose, an error when there is one, and the filter that is on. The rest is under More.
    private var statusLines: [Line] {
        if isEditingStatuses { return StatusFilter.allCases.map { .check($0) } }
        let shown = StatusFilter.allCases.filter {
            statuses.contains($0) || ($0 == .errored && model.counts[.status(.errored)] > 0) || (!showsMoreStatuses && model.sidebar.status == .status($0))
        }
        let rest = StatusFilter.allCases.filter { !shown.contains($0) }
        return shown.map { .row(.status($0)) } + (rest.isEmpty ? [] : [.more]) + (showsMoreStatuses ? rest.map { .row(.status($0)) } : [])
    }

    /// Every line of the open sections, from top to bottom.
    private var lines: [Line] {
        var rows: [SidebarSelection] = []
        if showsSearch { rows.append(.search) }
        if showsFeeds { rows.append(.rss) }
        var lines = rows.map(Line.row)
        if isStatusExpanded { lines += statusLines }
        rows = []
        if isCategoriesExpanded { rows += [.uncategorized] + model.categoryNames.map { .category($0) } }
        if showsTags, isTagsExpanded { rows += [.untagged] + model.tagNames.map { .tag($0) } }
        if showsTrackers, isTrackersExpanded { rows += [.trackerless, .trackerError] + model.counts.trackerHosts.map { .tracker($0) } }
        return lines + rows.map(Line.row)
    }

    private func row(_ symbol: String, _ label: String, _ selection: SidebarSelection) -> some View {
        SidebarRow(symbol: symbol, label: label)
            .badge(model.counts[selection])
            .tag(selection)
            .contextMenu { SidebarMenu(model: model, selection: selection).labelStyle(.titleAndIcon) }
    }

    private func assign(_ items: [TorrentDrag], _ category: String) -> Bool {
        items.forEach { model.setCategory($0.id, category) }
        return true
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
}

/// A section's title with a button to add something to it.
private struct AddingHeader: View {
    let title: String
    let help: String
    let add: () -> Void

    var body: some View {
        HoverHeader(title: title) {
            Button(help, systemImage: "plus", action: add).labelStyle(.iconOnly).help(help)
        }
    }
}

/// A section's title, with its chevron, and a button that is visible under the pointer.
private struct HoverHeader<Action: View>: View {
    let title: String
    var isAlwaysShown = false
    @ViewBuilder let action: Action
    @State private var isUnderPointer = false
    /// From the start of the title to the chevron.
    @State private var room: CGFloat?

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            action
                .buttonStyle(.borderless)
                // Above the numbers of the rows.
                .padding(.trailing, 12)
                .opacity(isUnderPointer || isAlwaysShown ? 1 : 0)
                // VoiceOver has no pointer.
                .accessibilityHidden(false)
        }
        // Not the title's own width: the list makes that shorter for the chevron, but only while the
        // pointer is on the title, and at the edges of the row the button would be on the chevron.
        .frame(width: room)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RowHover(isUnderPointer: $isUnderPointer, room: $room))
    }
}

/// Watches the pointer over the whole row of the list. Under the pointer the list makes the title
/// shorter to put its chevron next to it, so `onHover` on the title would leave the chevron out.
/// It also keeps the chevron visible when the pointer is somewhere else, where the list hides it.
private struct RowHover: NSViewRepresentable {
    @Binding var isUnderPointer: Bool
    @Binding var room: CGFloat?

    func makeNSView(context: Context) -> Watcher { Watcher() }
    func updateNSView(_ view: Watcher, context: Context) {
        view.changed = { isUnderPointer = $0 }
        view.measured = { room = $0 }
    }

    static func dismantleNSView(_ view: Watcher, coordinator: ()) { view.stop() }

    final class Watcher: NSView {
        var changed: (Bool) -> Void = { _ in }
        var measured: (CGFloat) -> Void = { _ in }
        private var room: CGFloat = 0
        private weak var row: NSView?
        private var area: NSTrackingArea?
        private weak var chevron: NSView?
        private var hiding: NSKeyValueObservation?
        private var moving: NSKeyValueObservation?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            watch()
        }

        // The list can put the title into another row.
        override func layout() {
            super.layout()
            watch()
            measure()
        }

        private func watch() {
            let found = window == nil ? nil : sequence(first: self as NSView, next: \.superview).first { $0 is NSTableRowView }
            guard found !== row || area == nil else {
                if let found { showChevron(in: found) }
                return
            }
            // The old row can't tell anymore that the pointer left it.
            if row != nil { DispatchQueue.main.async { [weak self] in self?.changed(false) } }
            stop()
            guard let found else { return }
            let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
            found.addTrackingArea(area)
            row = found
            self.area = area
            showChevron(in: found)
        }

        private func showChevron(in row: NSView) {
            guard let button = row.subviews.first(where: { $0.identifier == NSOutlineView.showHideButtonIdentifier }), button !== chevron else { return }
            chevron = button
            hiding = button.observe(\.isHidden, options: .initial) { button, _ in
                MainActor.assumeIsolated { if button.isHidden { button.isHidden = false } }
            }
            moving = button.observe(\.frame) { [weak self] _, _ in MainActor.assumeIsolated { self?.measure() } }
            measure()
        }

        private func measure() {
            guard let row, let chevron else { return }
            let found = chevron.frame.minX - convert(bounds, to: row).minX
            guard found > 0, found != room else { return }
            room = found
            // SwiftUI can be in the middle of an update here.
            RunLoop.main.perform(inModes: [.common]) { [weak self] in MainActor.assumeIsolated { self?.measured(found) } }
        }

        func stop() {
            hiding = nil
            moving = nil
            chevron = nil
            if let area { row?.removeTrackingArea(area) }
            row = nil
            area = nil
        }

        override func mouseEntered(with event: NSEvent) { changed(true) }
        override func mouseExited(with event: NSEvent) { changed(false) }
    }
}

#Preview {
    let model = AppModel()
    SidebarView()
        .environment(model)
        .environment(Servers(local: model))
        .frame(width: 240, height: 520)
}
