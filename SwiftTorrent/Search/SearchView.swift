import SwiftUI
import UniformTypeIdentifiers

/// Searches torrent sites through plugins, with a tab for every search.
struct SearchView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("searchCategory") private var category = "all"
    @State private var words = ""
    @State private var plugin = ""     // "" = all that are on
    @State private var selected: SearchJob.ID?
    @State private var showsPlugins = false

    private var store: SearchStore { model.search }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField("Search Torrents", text: $words).textFieldStyle(.roundedBorder).onSubmit(start)
                Picker("Category", selection: $category) { ForEach(SearchStore.categories, id: \.0) { Text($0.1).tag($0.0) } }.labelsHidden().fixedSize()
                Picker("Plugins", selection: $plugin) {
                    Text("All Plugins").tag("")
                    ForEach(store.plugins) { Text($0.name).tag($0.id) }
                }
                .labelsHidden().fixedSize()
                Button("Search", action: start).disabled(words.isEmpty || store.plugins.isEmpty)
                Button("Plugins…") { showsPlugins = true }
            }
            .padding(8)
            Divider()
            if store.plugins.isEmpty {
                ContentUnavailableView {
                    Label("No Search Plugins", systemImage: "puzzlepiece.extension")
                } description: {
                    Text(SearchStore.python == nil ? "Search needs Python 3. Install it from python.org or with Homebrew, then add plugins."
                         : "Each plugin searches one site. The ones made for qBittorrent work here.")
                } actions: {
                    Button("Add Plugins…") { showsPlugins = true }
                }
                .frame(maxHeight: .infinity)   // or the search field above it is in the middle of the page
            } else if store.jobs.isEmpty {
                ContentUnavailableView("Search Torrent Sites", systemImage: "magnifyingglass", description: Text("Results from all plugins appear here together."))
                    .frame(maxHeight: .infinity)
            } else {
                tabs
                Divider()
                if let job = store.jobs.first(where: { $0.id == selected }) ?? store.jobs.last { SearchResults(job: job).id(job.id) }
            }
        }
        .sheet(isPresented: $showsPlugins) { PluginsSheet(store: store) }
    }

    private var tabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(store.jobs) { job in
                    let isShown = job.id == (store.jobs.contains { $0.id == selected } ? selected : store.jobs.last?.id)
                    HStack(spacing: 5) {
                        if job.state == .running { ProgressView().controlSize(.mini) }
                        Button("\(job.words) (\(job.results.count))") { selected = job.id }.buttonStyle(.plain)
                        Button("Close", systemImage: "xmark") { store.close(job.id) }
                            .labelStyle(.iconOnly).buttonStyle(.plain).font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(isShown ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.1), in: .capsule)
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
        }
    }

    private func start() { selected = store.search(words, category: category, plugins: plugin.isEmpty ? nil : [plugin])?.id }
}

private struct SearchResults: View {
    @Environment(AppModel.self) private var model
    let job: SearchJob

    @State private var filter = ""
    @State private var minimumSeeds = 0
    @State private var minimumMiB = 0
    @State private var maximumMiB = 0
    @State private var sort = [KeyPathComparator(\SearchResult.seeds, order: .reverse)]
    @State private var selection = Set<SearchResult.ID>()

    private var rows: [SearchResult] {
        let words = filter.split(separator: " ")
        return job.results.filter { result in
            words.allSatisfy { result.name.localizedCaseInsensitiveContains($0) } && result.seeds >= (minimumSeeds > 0 ? minimumSeeds : -1)
                && (minimumMiB == 0 || result.size >= Int64(minimumMiB) << 20) && (maximumMiB == 0 || result.size <= Int64(maximumMiB) << 20)
        }
        .sorted(using: sort)
    }

    var body: some View {
        let rows = rows
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                TextField("Filter Results", text: $filter).textFieldStyle(.roundedBorder).frame(maxWidth: 220)
                number("Seeds from", $minimumSeeds)
                number("Size from", $minimumMiB)
                number("to", $maximumMiB)
                Text("MiB").foregroundStyle(.secondary)
                Spacer()
                if !job.problems.isEmpty {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(QB.lock)
                        .help(job.problemLines.joined(separator: "\n"))
                        .accessibilityLabel(job.problemLines.joined(separator: " "))
                }
                Text(rows.count == job.results.count ? "\(rows.count) results" : "\(rows.count) of \(job.results.count)").foregroundStyle(.secondary).monospacedDigit()
                if job.state == .running { Button("Stop") { job.stop() } }
                Button("Download") { download(selection) }.disabled(selection.isEmpty)
            }
            .padding(8)
            Divider()
            Table(rows, selection: $selection, sortOrder: $sort) {
                TableColumn("Name", value: \.name) { Text($0.name).lineLimit(1).truncationMode(.middle).help($0.name) }.width(min: 220, ideal: 420)
                TableColumn("Size", value: \.size) { Text($0.size < 0 ? "–" : Format.size($0.size)).monospacedDigit() }.width(min: 60, ideal: 80)
                TableColumn("Seeds", value: \.seeds) { Text($0.seeds < 0 ? "–" : $0.seeds.formatted()).monospacedDigit() }.width(min: 46, ideal: 60)
                TableColumn("Leechers", value: \.leechers) { Text($0.leechers < 0 ? "–" : $0.leechers.formatted()).monospacedDigit() }.width(min: 50, ideal: 66)
                TableColumn("Site", value: \.pluginName) { Text($0.pluginName).foregroundStyle(.quiet) }.width(min: 70, ideal: 110)
                TableColumn("Published", value: \.dateSort) { Text(Format.date($0.date)).foregroundStyle(.quiet) }.width(min: 90, ideal: 140)
            }
            .tableStyle(.inset(alternatesRowBackgrounds: true))
            .contextMenu(forSelectionType: SearchResult.ID.self) { ids in
                Group {
                    let chosen = job.results.filter { ids.contains($0.id) }
                    if !chosen.isEmpty {
                        let hasPage = chosen.contains { !$0.page.isEmpty }
                        Button(chosen.count > 1 ? "Download \(chosen.count) Torrents" : "Download Torrent", systemImage: "arrow.down.circle") { download(ids) }
                        if hasPage { Button("Open Page", systemImage: "safari") { chosen.compactMap { URL(string: $0.page) }.forEach(RSSView.openPage) } }
                        Divider()
                        Menu("Copy", systemImage: "doc.on.doc") {
                            Button("Name") { AppModel.copy(chosen.map(\.name).joined(separator: "\n")) }
                            Button("Link") { AppModel.copy(chosen.map(\.link).joined(separator: "\n")) }
                            if hasPage { Button("Page Address") { AppModel.copy(chosen.map(\.page).filter { !$0.isEmpty }.joined(separator: "\n")) } }
                        }
                    }
                }
                .labelStyle(.titleAndIcon)
            } primaryAction: { download($0) }
            .overlay {
                if rows.isEmpty {
                    // With results that the filter hides, the sites aren't the reason.
                    NoResults(isRunning: job.state == .running, problems: job.results.isEmpty ? job.problemLines : [])
                }
            }
        }
    }

    private func number(_ title: String, _ value: Binding<Int>) -> some View {
        HStack(spacing: 4) {
            Text(title).foregroundStyle(.secondary)
            TextField("", value: value, format: .number).labelsHidden().textFieldStyle(.roundedBorder).frame(width: 60)
        }
    }

    private func download(_ ids: Set<SearchResult.ID>) {
        let chosen = job.results.filter { ids.contains($0.id) }
        model.fetch {
            var sources: [URL] = []
            for result in chosen { if let url = await model.search.source(of: result) { sources.append(url) } }
            if !model.open(sources) { model.tell(AppMessage(title: "No torrent for it", text: "The site didn\u{2019}t give a torrent. Open its page to look for another one.")) }
        }
    }
}

private struct NoResults: View {
    let isRunning: Bool
    let problems: [String]

    var body: some View {
        VStack(spacing: 8) {
            Text(isRunning ? "Searching…" : "Nothing found")
            if !isRunning, !problems.isEmpty { Text(problems.joined(separator: "\n")).font(.callout).multilineTextAlignment(.center) }
        }
        .foregroundStyle(.secondary)
        .padding()
    }
}

private struct PluginsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: SearchStore
    @State private var selection: String?
    @State private var problem: String?
    @State private var asksForAddress = false
    /// Nothing is installed before this has been read and agreed to.
    @State private var pending: [URL] = []

    var body: some View {
        DialogFrame("Search plugins", width: 440) {
            if store.plugins.isEmpty {
                ContentUnavailableView {
                    Label("No Plugins Yet", systemImage: "puzzlepiece.extension")
                } description: {
                    Text("Each plugin searches one site.")
                } actions: {
                    Button("Get the Official Ones…") { Task { await findOfficial() } }.disabled(store.isBusy)
                }
                .frame(height: 220)
            } else {
                List(store.plugins, selection: $selection) { plugin in
                    HStack {
                        TwoLines(name: plugin.name, detail: store.needsSetup(plugin.id) ? "Not used until you set up the Jackett program"
                                 : "\(URL(string: plugin.url)?.host() ?? plugin.url), version \(plugin.version)")
                        Spacer()
                        Toggle(plugin.name, isOn: Binding(get: { plugin.isEnabled }, set: { store.setEnabled(plugin.id, $0) }))
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                    .padding(.vertical, 2)
                    .contextMenu { Button("Remove Plugin", systemImage: "trash", role: .destructive) { store.remove(plugin.id) }.labelStyle(.titleAndIcon) }
                }
                .dialogList()
                .frame(height: 230)
            }
            if let problem { Text(problem).foregroundStyle(QB.error).font(.callout).lineLimit(4).fixedSize(horizontal: false, vertical: true) }
        } extra: {
            Menu("Add") {
                Button("From a File…", action: chooseFiles)
                Button("From a Web Address…") { asksForAddress = true }
                Button("Official Plugins…") { Task { await findOfficial() } }
                if !fromQBittorrent.isEmpty { Button("The Ones in qBittorrent…") { pending = fromQBittorrent } }
            }
            .fixedSize().disabled(store.isBusy)
            Button("Remove") { if let selection { store.remove(selection) } }.disabled(selection == nil || store.isBusy)
            if store.isBusy { ProgressView().controlSize(.small) }
        } buttons: {
            CloseButton { dismiss() }
        }
        .sheet(isPresented: $asksForAddress) {
            LineSheet("Add a plugin", field: "Address", example: "https://example.org/plugin.py", button: "Continue") {
                if let url = URL(string: $0), AppModel.isWebAddress($0) { pending = [url] } else { problem = "That is not a web address." }
            }
        }
        .sheet(isPresented: Binding(get: { !pending.isEmpty && !asksForAddress }, set: { if !$0 { pending = [] } })) {
            InstallPluginsSheet(sources: pending) { agreed in
                let sources = pending
                pending = []
                if agreed { Task { problem = await store.install(sources) } }
            }
        }
    }

    private var fromQBittorrent: [URL] {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/qBittorrent/nova3/engines")
        return ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "py" && $0.lastPathComponent != "__init__.py" }
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.pythonScript]
        if panel.runModal() == .OK { pending = panel.urls }
    }

    private func findOfficial() async {
        problem = await store.checkOfficial()
        guard problem == nil else { return }
        if store.available.isEmpty { problem = "All official plugins are installed and up to date." }
        pending = store.available.compactMap { URL(string: SearchStore.officialFolder + $0 + ".py") }
    }
}

/// Says what a plugin can do before it is installed.
private struct InstallPluginsSheet: View {
    let sources: [URL]
    let finish: (_ agreed: Bool) -> Void

    private struct File: Identifiable { let id: URL }

    var body: some View {
        DialogFrame(sources.count == 1 ? "Install this plugin?" : "Install \(sources.count) plugins?") {
            RowsBox(items: sources.map(File.init), limit: 6) { file in
                Label(file.id.lastPathComponent, systemImage: "puzzlepiece.extension").lineLimit(1).truncationMode(.middle).help(file.id.absoluteString)
            }
            DialogWarning(text: "Plugins are small programs that run with your permissions. Only install ones you trust.") { EmptyView() }
        } buttons: {
            CancelButton { finish(false) }
            // Not for the Return key: this one needs a look.
            Button("Install") { finish(true) }
        }
    }
}

#if DEBUG
#Preview("Nothing found") {
    NoResults(isRunning: false, problems: ["Connection error: Forbidden", "Connection error: <none>", "JSONDecodeError: Expecting value"].enumerated().map {
        SearchJob.sentence(for: $1, from: ["EZTV", "Solid Torrents", "torrents-csv"][$0])
    }).frame(width: 520, height: 200)
}
#Preview("Plugins") { PluginsSheet(store: AppModel().search) }
#Preview("Install") { InstallPluginsSheet(sources: ["eztv.py", "limetorrents.py"].map { URL(fileURLWithPath: "/" + $0) }) { _ in } }
#endif
