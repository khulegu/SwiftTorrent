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
            } else if store.jobs.isEmpty {
                ContentUnavailableView("Search Torrent Sites", systemImage: "magnifyingglass", description: Text("Results from all plugins appear here together."))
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
                        .help(job.problems.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: "\n"))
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
                TableColumn("Site", value: \.pluginName) { Text($0.pluginName).foregroundStyle(.secondary) }.width(min: 70, ideal: 110)
                TableColumn("Published", value: \.dateSort) { Text(Format.date($0.date)).foregroundStyle(.secondary) }.width(min: 90, ideal: 140)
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
            .overlay { if rows.isEmpty { Text(job.state == .running ? "Searching…" : "Nothing found").foregroundStyle(.secondary) } }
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
        Task {
            var sources: [URL] = []
            for result in chosen { if let url = await model.search.source(of: result) { sources.append(url) } }
            if !model.open(sources) { model.errorMessage = "The site didn\u{2019}t give a torrent for it." }
        }
    }
}

private struct PluginsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: SearchStore
    @State private var selection: String?
    @State private var problem: String?
    @State private var asksForAddress = false
    @State private var address = ""
    /// Nothing is installed before this has been read and agreed to.
    @State private var pending: [URL] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Search Plugins").font(.title3.weight(.semibold))
                Spacer()
                if store.isBusy { ProgressView().controlSize(.small) }
            }
            Table(store.plugins, selection: $selection) {
                TableColumn("On") { plugin in
                    Toggle("", isOn: Binding(get: { plugin.isEnabled }, set: { store.setEnabled(plugin.id, $0) })).labelsHidden()
                }
                .width(28)
                TableColumn("Name", value: \.name)
                TableColumn("Version", value: \.version).width(60)
                TableColumn("Site", value: \.url)
            }
            .contextMenu(forSelectionType: String.self) { ids in
                if let id = ids.first { Button("Remove Plugin", systemImage: "trash", role: .destructive) { store.remove(id) }.labelStyle(.titleAndIcon) }
            }
            .overlay { if store.plugins.isEmpty { Text("No plugins yet").foregroundStyle(.secondary) } }
            if let problem { Text(problem).foregroundStyle(QB.error).font(.callout).lineLimit(4) }
            HStack {
                Menu("Add") {
                    Button("From File…", action: chooseFiles)
                    Button("From Web Address…") { address = ""; asksForAddress = true }
                    Button("Official Plugins…") { Task { await findOfficial() } }
                    if !fromQBittorrent.isEmpty { Button("The Ones in qBittorrent") { pending = fromQBittorrent } }
                }
                .fixedSize()
                Button("Remove") { if let selection { store.remove(selection) } }.disabled(selection == nil)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .disabled(store.isBusy)
        }
        .padding(20)
        .frame(width: 600, height: 420)
        .alert("Plugin Address", isPresented: $asksForAddress) {
            TextField("https://…/plugin.py", text: $address)
            Button("Continue") { if let url = URL(string: address), AppModel.isWebAddress(address) { pending = [url] } else { problem = "That is not a web address." } }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(pending.count == 1 ? "Install \u{201C}\(pending[0].lastPathComponent)\u{201D}?" : "Install \(pending.count) Plugins?",
                            isPresented: Binding(get: { !pending.isEmpty }, set: { if !$0 { pending = [] } })) {
            Button("Install") {
                let sources = pending
                Task { problem = await store.install(sources) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(pending.map(\.lastPathComponent).joined(separator: ", ")
                 + "\n\nPlugins are small programs that run with your permissions. Only install ones you trust.")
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
