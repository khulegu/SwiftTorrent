import SwiftUI
import WebKit

/// The RSS reader: feeds, their articles, and the article itself.
struct RSSView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: String?
    @State private var articleSelection = Set<RSSArticle.ID>()
    @State private var showsUnreadOnly = false
    @State private var prompt: Prompt?
    @State private var text = ""
    @State private var showsRules = false

    private enum Prompt: Identifiable {
        case addFeed(String), addFolder(String), rename(RSSFeed.ID), address(RSSFeed.ID)
        var id: String { String(describing: self) }
    }

    private var store: RSSStore { model.rss }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button("Add Feed…", systemImage: "plus") { ask(.addFeed(selectedFolder), "") }
                Button("Refresh All", systemImage: "arrow.clockwise") { store.refreshAll() }
                    .disabled(store.feeds.isEmpty)
                Toggle("Unread Only", isOn: $showsUnreadOnly).toggleStyle(.checkbox)
                Spacer()
                if !RSSStore.downloadsAutomatically {
                    Text("Automatic downloads are off").foregroundStyle(.secondary).font(.callout)
                }
                Button("Download Rules…", systemImage: "wand.and.stars") { showsRules = true }
            }
            .padding(8)
            Divider()
            if store.feeds.isEmpty && store.folders.isEmpty {
                ContentUnavailableView {
                    Label("No Feeds", systemImage: "dot.radiowaves.up.forward")
                } description: {
                    Text("Add the address of an RSS feed to see its new torrents here, or have them downloaded by a rule.")
                } actions: {
                    Button("Add Feed…") { ask(.addFeed(""), "") }
                }
                .frame(maxHeight: .infinity)   // or the buttons above it are in the middle of the page
            } else {
                HSplitView {
                    feedList.frame(minWidth: 180, idealWidth: 230, maxWidth: 360, maxHeight: .infinity)
                    VSplitView {
                        articleList.frame(maxWidth: .infinity, minHeight: 140, maxHeight: .infinity)
                        ArticleDetail(article: currentArticle) { download($0) }.frame(maxWidth: .infinity, minHeight: 120, idealHeight: 260, maxHeight: .infinity)
                    }
                    .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
                    .layoutPriority(1)
                }
            }
        }
        .sheet(isPresented: $showsRules) { RSSRulesSheet(store: store) }
        .sheet(item: $prompt) { prompt in
            switch prompt {
            case .addFeed(let folder):
                LineSheet("Add a feed", field: "Address", example: "https://example.org/rss", button: "Add") { if let id = store.addFeed($0, in: folder) { selection = id } }
            case .addFolder(let folder): LineSheet("New folder", example: "For example Shows", button: "Create") { store.addFolder($0, in: folder) }
            case .rename(let id): LineSheet("Rename this feed", text: text, button: "Rename") { store.renameFeed(id, to: $0) }
            case .address(let id): LineSheet("Address of the feed", text: text, field: "Address", button: "Save") { store.setURL(id, $0) }
            }
        }
        .onAppear { if selection == nil { selection = "all" } }
        .onChange(of: store.feeds.map(\.id) + store.folders) { if !isSelectionThere { selection = "all" } }
    }

    // MARK: Feeds

    private struct Node: Identifiable {
        var id: String
        var name: String
        var feed: RSSFeed?
        var children: [Node]?
    }

    private func nodes(in folder: String) -> [Node] {
        store.folders.filter { RSSStore.parent(of: $0) == folder }.map { Node(id: "folder:" + $0, name: RSSStore.name(of: $0), children: nodes(in: $0)) }
            + store.feeds.filter { $0.folder == folder }.map { Node(id: $0.id, name: $0.name, feed: $0) }
    }

    private var feedList: some View {
        List(selection: $selection) {
            Label("All Articles", systemImage: "tray.full").badge(store.unread).tag("all")
            OutlineGroup(nodes(in: ""), children: \.children) { node in
                Label {
                    Text(node.name).lineLimit(1)
                } icon: {
                    if node.feed?.isLoading == true { ProgressView().controlSize(.mini) }
                    else if node.feed?.error != nil { Image(systemName: "exclamationmark.triangle").foregroundStyle(QB.error) }
                    else { Image(systemName: node.feed == nil ? "folder" : "dot.radiowaves.up.forward") }
                }
                .badge(node.feed?.unread ?? 0)
                .help(node.feed.map { $0.error ?? $0.url } ?? node.name)
                .tag(node.id)
                .contextMenu { menu(for: node).labelStyle(.titleAndIcon) }
            }
        }
        .contextMenu {
            Group {
                Button("Add Feed…", systemImage: "plus") { ask(.addFeed(""), "") }
                Button("New Folder…", systemImage: "folder.badge.plus") { ask(.addFolder(""), "") }
            }
            .labelStyle(.titleAndIcon)
        }
        .onChange(of: selection) { articleSelection = [] }
    }

    @ViewBuilder
    private func menu(for node: Node) -> some View {
        if let feed = node.feed {
            Button("Refresh", systemImage: "arrow.clockwise") { store.refresh([feed.id]) }
            if feed.unread > 0 { Button("Mark All as Read", systemImage: "checkmark.circle") { store.markAllRead([feed.id]) } }
            Divider()
            Button("Rename…", systemImage: "pencil") { ask(.rename(feed.id), feed.name) }
            Button("Change Address…", systemImage: "link") { ask(.address(feed.id), feed.url) }
            Button("Copy Address", systemImage: "doc.on.doc") { AppModel.copy(feed.url) }
            if !store.folders.isEmpty {
                Menu("Move To", systemImage: "folder") {
                    Toggle("Top Level", isOn: Binding(get: { feed.folder.isEmpty }, set: { _ in store.moveFeed(feed.id, to: "") }))
                    ForEach(store.folders, id: \.self) { folder in
                        Toggle(folder.replacingOccurrences(of: "\\", with: " ▸ "),
                               isOn: Binding(get: { feed.folder == folder }, set: { _ in store.moveFeed(feed.id, to: folder) }))
                    }
                }
            }
            Divider()
            Button("Remove Feed", systemImage: "trash", role: .destructive) { store.removeFeeds([feed.id]) }
        } else {
            let path = String(node.id.dropFirst("folder:".count))
            Button("Add Feed…", systemImage: "plus") { ask(.addFeed(path), "") }
            Button("New Folder…", systemImage: "folder.badge.plus") { ask(.addFolder(path), "") }
            Divider()
            Button("Remove Folder and Its Feeds", systemImage: "trash", role: .destructive) { store.removeFolder(path) }
        }
    }

    private var selectedFolder: String {
        guard let selection else { return "" }
        if selection.hasPrefix("folder:") { return isSelectionThere ? String(selection.dropFirst("folder:".count)) : "" }
        return store.feed(selection)?.folder ?? ""
    }

    /// The list keeps the selection of a feed or folder that was removed.
    private var isSelectionThere: Bool {
        guard let selection, selection != "all" else { return true }
        return selection.hasPrefix("folder:") ? store.folders.contains(String(selection.dropFirst("folder:".count))) : store.feed(selection) != nil
    }

    // MARK: Articles

    private struct Row: Identifiable {
        var feed: RSSFeed.ID
        var feedName: String
        var article: RSSArticle
        /// Two feeds of a site can have the same article.
        var id: String { feed + "\n" + article.id }
    }

    private var rows: [Row] {
        let shown = store.feeds.filter { feed in
            guard let selection, selection != "all" else { return true }
            if selection.hasPrefix("folder:") {
                let path = String(selection.dropFirst("folder:".count))
                return feed.folder == path || feed.folder.hasPrefix(path + "\\")
            }
            return feed.id == selection
        }
        return shown.flatMap { feed in feed.articles.map { Row(feed: feed.id, feedName: feed.name, article: $0) } }
            .filter { !showsUnreadOnly || !$0.article.isRead || articleSelection.contains($0.id) }
            .sorted { $0.article.date > $1.article.date }
    }

    private var currentArticle: RSSArticle? {
        articleSelection.count == 1 ? rows.first { articleSelection.contains($0.id) }?.article : nil
    }

    private var articleList: some View {
        Table(rows, selection: $articleSelection) {
            TableColumn("Title") { row in
                Text(row.article.title).fontWeight(row.article.isRead ? .regular : .semibold).lineLimit(1).help(row.article.title)
            }
            .width(min: 200, ideal: 420)
            TableColumn("Feed") { Text($0.feedName).foregroundStyle(.quiet).lineLimit(1) }.width(min: 80, ideal: 130)
            TableColumn("Date") { Text(Format.date($0.article.date)).foregroundStyle(.quiet) }.width(min: 110, ideal: 150)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: true))
        .contextMenu(forSelectionType: Row.ID.self) { ids in
            Group {
                let chosen = rows.filter { ids.contains($0.id) }
                if !chosen.isEmpty {
                    let count = addresses(of: chosen).count
                    Button(count > 1 ? "Download \(count) Torrents" : "Download Torrent", systemImage: "arrow.down.circle") { model.open(addresses(of: chosen)) }
                        .disabled(count == 0)
                    if chosen.contains(where: { !$0.article.link.isEmpty }) {
                        Button("Open Page", systemImage: "safari") { chosen.compactMap { URL(string: $0.article.link) }.forEach(Self.openPage) }
                    }
                    Divider()
                    if chosen.contains(where: { !$0.article.isRead }) { Button("Mark as Read", systemImage: "checkmark.circle") { mark(chosen, read: true) } }
                    if chosen.contains(where: \.article.isRead) { Button("Mark as Unread", systemImage: "circle") { mark(chosen, read: false) } }
                }
            }
            .labelStyle(.titleAndIcon)
        } primaryAction: { ids in
            model.open(addresses(of: rows.filter { ids.contains($0.id) }))
        }
        .onChange(of: articleSelection) { mark(rows.filter { articleSelection.contains($0.id) && !$0.article.isRead }, read: true) }
    }

    private func mark(_ rows: [Row], read: Bool) {
        for (feed, group) in Dictionary(grouping: rows, by: \.feed) { store.markRead(Set(group.map(\.article.id)), in: feed, read: read) }
    }

    /// Each once, also when two feeds have it. Together, several don't ask one by one.
    private func addresses(of rows: [Row]) -> [URL] {
        var seen: Set<String> = []
        return rows.map(\.article.torrentURL).filter { !$0.isEmpty && seen.insert($0).inserted }.compactMap(URL.init(string:))
    }

    private func download(_ article: RSSArticle) {
        if let url = URL(string: article.torrentURL) { model.open([url]) }
    }

    /// Only web pages: a feed could name a file or another app.
    static func openPage(_ url: URL) {
        if ["http", "https"].contains(url.scheme?.lowercased() ?? "") { NSWorkspace.shared.open(url) }
    }

    // MARK: Prompts

    private func ask(_ new: Prompt, _ value: String) { text = value; prompt = new }
}

private struct ArticleDetail: View {
    let article: RSSArticle?
    let download: (RSSArticle) -> Void

    var body: some View {
        if let article {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(article.title).font(.headline).textSelection(.enabled)
                        Text([Format.date(article.date), article.author].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let url = URL(string: article.link), !article.link.isEmpty { Button("Open Page") { RSSView.openPage(url) } }
                    Button("Download") { download(article) }.disabled(article.torrentURL.isEmpty)
                }
                .padding(12)
                Divider()
                ArticleText(html: article.description)
            }
            .background(Color(nsColor: .controlBackgroundColor))
        } else {
            ContentUnavailableView("No Article Selected", systemImage: "doc.text")
        }
    }
}

/// Shows an article's own HTML. Scripts are off, and links open in the browser.
private struct ArticleText: NSViewRepresentable {
    let html: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.setValue(false, forKey: "drawsBackground")
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        guard context.coordinator.shown != html else { return }
        context.coordinator.shown = html
        view.loadHTMLString("""
        <meta charset="utf-8"><meta name="color-scheme" content="light dark"><style>body{font:13px/1.5 -apple-system;margin:12px;overflow-wrap:anywhere}img{max-width:100%;height:auto}</style>\(html)
        """, baseURL: nil)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var shown: String?

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard action.navigationType != .other else { return action.targetFrame?.isMainFrame == false ? .cancel : .allow }
            if action.navigationType == .linkActivated, let url = action.request.url { RSSView.openPage(url) }
            return .cancel
        }
    }
}
