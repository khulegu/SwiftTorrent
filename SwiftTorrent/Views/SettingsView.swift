import SwiftUI

/// A window like System Settings: the pages on the left, with a search field above them.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    private let navigator = SettingsNavigator.shared

    var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            SettingsSidebar(navigator: navigator)
                .toolbar(removing: .sidebarToggle)
                .navigationSplitViewColumnWidth(min: 215, ideal: 215, max: 280)
        } detail: {
            SettingsPageView(page: navigator.page)
                .navigationTitle(navigator.page.title)
                .toolbar {
                    ToolbarItem(placement: .navigation) {
                        ControlGroup {
                            Button("Back", systemImage: "chevron.left") { navigator.goBack() }
                                .disabled(!navigator.canGoBack).keyboardShortcut("[")
                            Button("Forward", systemImage: "chevron.right") { navigator.goForward() }
                                .disabled(!navigator.canGoForward).keyboardShortcut("]")
                        }
                        .controlGroupStyle(.navigation)
                    }
                }
        }
        .frame(minWidth: 700, idealWidth: 760, minHeight: 420, idealHeight: 640)
        .background(SettingsWindowLook())
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).debounce(for: .milliseconds(300), scheduler: DispatchQueue.main)) { _ in
            model.reloadSettings()
        }
        .onDisappear { model.reloadSettings() }
    }
}

private struct SettingsPageView: View {
    let page: SettingsPage

    var body: some View {
        switch page {
        case .app: AppSettingsView()
        case .general: GeneralSettingsView()
        case .servers: ServersSettingsView()
        case .interface: InterfaceSettingsView()
        case .downloads: DownloadsSettingsView()
        case .categories: CategoriesSettingsView()
        case .automation: AutomationSettingsView()
        case .rss: RSSSettingsView()
        case .connection: ConnectionSettingsView()
        case .speed: SpeedSettingsView()
        case .bitTorrent: BitTorrentSettingsView()
        case .web: WebSettingsView()
        case .experimental: ExperimentalSettingsView()
        case .advanced: AdvancedSettingsView()
        }
    }
}

// MARK: - The sidebar

private struct SettingsSidebar: View {
    private enum Row: Hashable { case page(SettingsPage), hit(SettingsHit) }

    let navigator: SettingsNavigator
    @State private var query = ""
    @State private var chosen: SettingsHit?

    private var text: String { query.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        let results = results
        List(selection: selection) {
            if text.isEmpty {
                Section { AppRow().tag(Row.page(.app)) }
                ForEach(SettingsPage.groups, id: \.self) { group in
                    Section { ForEach(group) { PageRow(page: $0).tag(Row.page($0)) } }
                }
            } else {
                ForEach(results, id: \.page) { result in
                    Section {
                        PageRow(page: result.page).tag(Row.page(result.page))
                        ForEach(result.hits, id: \.self) { hit in
                            Text(hit.label).font(.callout).lineLimit(2).padding(.leading, 28).tag(Row.hit(hit))
                        }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .overlay { if !text.isEmpty, results.isEmpty { Text("No settings found").foregroundStyle(.secondary) } }
        .searchable(text: $query, placement: .sidebar, prompt: "Search Settings")
        .onSubmit(of: .search) {
            guard let first = results.first else { return }
            if let hit = first.hits.first, !first.page.title.localizedStandardContains(text) { choose(.hit(hit)) } else { choose(.page(first.page)) }
        }
        .onChange(of: query) { chosen = nil }
        .onChange(of: navigator.page) { if chosen?.page != navigator.page { chosen = nil } }
    }

    private var results: [(page: SettingsPage, hits: [SettingsHit])] {
        guard !text.isEmpty else { return [] }
        return SettingsPage.allCases.compactMap { page in
            let hits = page.hits(for: text)
            return hits.isEmpty && !page.title.localizedStandardContains(text) ? nil : (page, hits)
        }
    }

    private var selection: Binding<Row?> {
        Binding(get: { chosen.map(Row.hit) ?? .page(navigator.page) }, set: { $0.map(choose) })
    }

    private func choose(_ row: Row) {
        switch row {
        case .page(let page): chosen = nil; navigator.open(page)
        case .hit(let hit): chosen = hit; navigator.open(hit.page, section: hit.section)
        }
    }
}

/// The app itself, and whether it is at work.
private struct AppRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 9) {
            Image(nsImage: NSImage(named: NSImage.applicationIconName) ?? NSImage()).resizable().frame(width: 36, height: 36).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("SwiftTorrent").fontWeight(.medium)
                Text(model.isSessionPaused ? "Paused" : "Running").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

private struct PageRow: View {
    let page: SettingsPage

    var body: some View {
        Label { Text(page.title) } icon: { SettingsTile(symbol: page.symbol, color: page.color) }
            .padding(.vertical, 2)
    }
}

/// A white symbol on a small coloured tile, as in System Settings.
struct SettingsTile: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 20

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
            .fill(color.gradient)
            .strokeBorder(.white.opacity(0.22), lineWidth: 0.5)
            .frame(width: size, height: size)
            .overlay { Image(systemName: symbol).font(.system(size: size * 0.56, weight: .medium)).foregroundStyle(.white) }
            .accessibilityHidden(true)
    }
}

/// Settings windows have a centred title and can't be made larger. This one is like any other window.
private struct SettingsWindowLook: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Finder() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Finder: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.toolbarStyle = .unified
            // SwiftUI sets the kind of window up after this.
            DispatchQueue.main.async { [weak window] in window?.styleMask.formUnion([.resizable, .miniaturizable]) }
        }
    }
}

#Preview {
    SettingsView()
        .environment(AppModel())
        .environment(Servers(local: AppModel()))
        .frame(width: 760, height: 640)
}
