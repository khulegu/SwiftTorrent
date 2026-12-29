import Foundation
import Observation

struct SearchPlugin: Identifiable, Equatable {
    var id: String            // the file's name without .py
    var name: String
    var url: String
    var version: String
    var categories: [String]
    var isEnabled: Bool
}

struct SearchResult: Identifiable {
    let id: Int
    var name: String
    var size: Int64
    var seeds: Int
    var leechers: Int
    var link: String
    var page: String
    var date: Date?
    var plugin: String
    var pluginName: String

    var dateSort: Date { date ?? .distantPast }
}

/// One search, in as many processes as there are plugins.
@MainActor
@Observable
final class SearchJob: Identifiable {
    enum State { case running, finished, stopped }

    let id: Int
    let words: String
    let category: String
    private(set) var results: [SearchResult] = []
    private(set) var state = State.running
    /// What went wrong, as a whole sentence, by plugin.
    private(set) var problems: [String: String] = [:]
    var problemLines: [String] { problems.sorted { $0.key < $1.key }.map(\.value) }
    @ObservationIgnored private var running: [String: Process] = [:]

    init(id: Int, words: String, category: String) {
        self.id = id
        self.words = words
        self.category = category
    }

    fileprivate func start(_ plugins: [SearchPlugin], store: SearchStore) {
        for plugin in plugins {
            let process = store.process(["search", store.file(plugin.id).path, category, words])
            guard let process else { 
                problems[plugin.name] = SearchStore.python == nil ? "\(plugin.name) needs Python 3." : "\(plugin.name) can\u{2019}t search through a SOCKS4 proxy."
                continue
            }
            let output = Pipe(), errors = Pipe()
            process.standardOutput = output
            process.standardError = errors
            do { try process.run() } catch { problems[plugin.name] = "\(plugin.name) didn\u{2019}t start. \(error.localizedDescription)"; continue }
            running[plugin.id] = process
            Task {
                do {
                    for try await line in output.fileHandleForReading.bytes.lines { add(line, plugin) }
                } catch {}
                let text = await Task.detached { String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self) }.value
                process.waitUntilExit()
                if state == .running, let last = text.split(whereSeparator: \.isNewline).last {
                    problems[plugin.name] = Self.sentence(for: String(last), from: plugin.name)
                    store.log("Search with \(plugin.name): \(last)", .warning)
                }
                running[plugin.id] = nil
                if running.isEmpty, state == .running { state = .finished }
            }
        }
        if running.isEmpty { state = .finished }
    }

    /// The last line a plugin wrote, in words that say what it means. The line itself goes to the log.
    nonisolated static func sentence(for line: String, from name: String) -> String {
        func has(_ words: String...) -> Bool { words.contains { line.localizedCaseInsensitiveContains($0) } }
        if has("Forbidden", "Unauthorized") { return "\(name) blocks apps like this one." }
        if has("Too Many Requests", "Service Unavailable") { return "\(name) is too busy right now." }
        if has("Connection error", "URLError", "HTTPError", "timed out", "TimeoutError", "ConnectionResetError", "RemoteDisconnected") { return "\(name) didn\u{2019}t answer." }
        return "\(name) gave an answer that its plugin can\u{2019}t read."
    }

    func stop() {
        guard state == .running else { return }
        state = .stopped
        running.values.forEach { $0.terminate() }
    }

    private struct Line: Decodable { var link, name, page: String; var size, date: Int64; var seeds, leech: Int }

    private func add(_ text: String, _ plugin: SearchPlugin) {
        guard state != .stopped, results.count < 20_000, let line = try? JSONDecoder().decode(Line.self, from: Data(text.utf8)), !line.link.isEmpty else { return }
        results.append(SearchResult(id: results.count, name: line.name, size: line.size, seeds: line.seeds, leechers: line.leech,
                                    link: line.link, page: line.page, date: line.date > 0 ? Date(timeIntervalSince1970: TimeInterval(line.date)) : nil,
                                    plugin: plugin.id, pluginName: plugin.name))
    }
}

/// The search plugins, in qBittorrent's format, and the searches made with them.
@MainActor
@Observable
final class SearchStore {
    static let categories = [("all", "All Categories"), ("movies", "Movies"), ("tv", "TV Shows"), ("music", "Music"), ("games", "Games"),
                             ("anime", "Anime"), ("software", "Software"), ("pictures", "Pictures"), ("books", "Books")]
    static let officialFolder = "https://raw.githubusercontent.com/qbittorrent/search-plugins/master/nova3/engines/"

    private(set) var plugins: [SearchPlugin] = []
    private(set) var jobs: [SearchJob] = []
    private(set) var isBusy = false
    /// Newer versions of installed plugins, and official ones that aren't installed.
    private(set) var official: [String: String] = [:]
    @ObservationIgnored private var nextJob = 1
    @ObservationIgnored private let folder = AppFolders.folder("search")
    @ObservationIgnored var log: (String, LogEntry.Level) -> Void = { _, _ in }

    init() { Task { await reload() } }

    func file(_ id: String) -> URL { folder.appendingPathComponent(id + ".py") }

    // MARK: Python

    /// The one from Settings, or the first that is really there. /usr/bin/python3 only opens an
    /// installer when Apple's command line tools are missing, so those are looked for instead.
    static var python: String? {
        let own = TorrentSettings.text("pythonPath")
        let places = own.isEmpty ? ["/opt/homebrew/bin/python3", "/usr/local/bin/python3", "/Library/Frameworks/Python.framework/Versions/Current/bin/python3",
                                    "/Library/Developer/CommandLineTools/usr/bin/python3", "/Applications/Xcode.app/Contents/Developer/usr/bin/python3"] : [own]
        return places.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// A Python process that sees neither the user's own modules nor settings (-I).
    fileprivate func process(_ arguments: [String]) -> Process? {
        guard let python = Self.python, let runner = Bundle.main.url(forResource: "search_runner", withExtension: "py") else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: python)
        process.arguments = ["-I", "-B", runner.path] + arguments
        process.standardInput = FileHandle.nullDevice
        var environment = ProcessInfo.processInfo.environment
        if let proxy = ProxyConfiguration.current, proxy.forGeneral {
            switch proxy.kind {
            case .http: for name in ["http_proxy", "https_proxy"] { environment[name] = proxy.url }
            case .socks5: environment["SEARCH_SOCKS_PROXY"] = proxy.url
            case .socks4: return nil   // the search would go around the proxy
            }
        }
        process.environment = environment
        return process
    }

    private func output(_ arguments: [String]) async -> (text: String, error: String)? {
        guard let process = process(arguments) else { return nil }
        let output = Pipe(), errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        do { try process.run() } catch { return nil }
        return await Task.detached {
            let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            let error = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            return (text, error.trimmingCharacters(in: .whitespacesAndNewlines))
        }.value
    }

    // MARK: Plugins

    private var disabled: Set<String> {
        get { Set(TorrentSettings.lines("disabledPlugins")) }
        set { UserDefaults.standard.set(newValue.sorted().joined(separator: "\n"), forKey: "disabledPlugins") }
    }

    private struct Info: Decodable { var name, url: String; var categories: [String] }

    func reload() async {
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "py" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        var found: [SearchPlugin] = []
        for file in files {
            let id = file.deletingPathExtension().lastPathComponent
            // Asking a plugin about itself starts Python, so what is known is kept.
            let version = Self.version(of: (try? String(contentsOf: file, encoding: .utf8)) ?? "")
            if let known = plugins.first(where: { $0.id == id && $0.version == version }) { found.append(known); continue }
            guard let answer = await output(["info", file.path]) else { continue }
            guard let info = try? JSONDecoder().decode(Info.self, from: Data(answer.text.utf8)) else {
                log("The search plugin \u{201C}\(id)\u{201D} doesn\u{2019}t work. \(answer.error)", .warning)
                continue
            }
            found.append(SearchPlugin(id: id, name: info.name.isEmpty ? id : info.name, url: info.url, version: version,
                                      categories: info.categories, isEnabled: !disabled.contains(id)))
        }
        plugins = found
    }

    static func version(of source: String) -> String {
        RSSRule.search("^\\s*#\\s*VERSION:\\s*([0-9.]+)", in: String(source.prefix(2000)))?.last
            ?? source.split(whereSeparator: \.isNewline).prefix(20).compactMap { RSSRule.search("^#\\s*VERSION:\\s*([0-9.]+)", in: String($0))?.last }.first ?? ""
    }

    func setEnabled(_ id: String, _ enabled: Bool) {
        if enabled { disabled.remove(id) } else { disabled.insert(id) }
        if let index = plugins.firstIndex(where: { $0.id == id }) { plugins[index].isEnabled = enabled }
    }

    func remove(_ id: String) {
        try? FileManager.default.trashItem(at: file(id), resultingItemURL: nil)
        plugins.removeAll { $0.id == id }
    }

    /// Jackett is a program of its own. Without its key every search gets a row that says so, instead of a torrent.
    func needsSetup(_ id: String) -> Bool {
        guard id == "jackett" else { return false }
        let text = (try? String(contentsOf: folder.appendingPathComponent("jackett.json"), encoding: .utf8)) ?? ""
        return text.isEmpty || text.contains("YOUR_API_KEY_HERE")
    }

    func isInstalled(_ file: URL) -> Bool { FileManager.default.fileExists(atPath: self.file(file.deletingPathExtension().lastPathComponent).path) }

    /// Takes over the plugins of the original qBittorrent. Without Python they wait until there is one.
    func bring(_ files: [URL], disabled names: [String]) {
        let new = files.filter { !isInstalled($0) }
        guard !new.isEmpty else { return }
        disabled.formUnion(Set(names).intersection(new.map { $0.deletingPathExtension().lastPathComponent }))
        Task {
            if let problem = await install(new, needsPython: false) { log(problem, .warning) }
        }
    }

    /// Installs plugins from files or web addresses. Returns what went wrong, if anything.
    func install(_ sources: [URL], needsPython: Bool = true) async -> String? {
        isBusy = true
        defer { isBusy = false }
        guard !needsPython || Self.python != nil else { return "Search needs Python 3. Install it from python.org or with Homebrew first." }
        var problems: [String] = []
        for source in sources {
            let name = source.lastPathComponent
            // The name becomes a file and a Python class, so nothing else is let through.
            guard name.range(of: "^[A-Za-z_][A-Za-z0-9_]*\\.py$", options: .regularExpression) != nil else { problems.append("\(name) isn\u{2019}t a plugin."); continue }
            do {
                let data: Data
                if source.isFileURL {
                    data = try Data(contentsOf: source)
                } else {
                    let (body, response) = try await ProxyConfiguration.session(for: \.forGeneral).data(from: source)
                    guard (response as? HTTPURLResponse)?.statusCode == 200 else { problems.append("\(name) wasn\u{2019}t found at that address."); continue }
                    data = body
                }
                let id = String(name.dropLast(3))
                guard String(decoding: data, as: UTF8.self).range(of: "class\\s+\(id)\\b", options: .regularExpression) != nil else { problems.append("\(name) isn\u{2019}t a plugin."); continue }
                try data.write(to: file(id), options: .atomic)
                plugins.removeAll { $0.id == id }
            } catch {
                problems.append("\(name): \(error.localizedDescription)")
            }
        }
        await reload()
        return problems.isEmpty ? nil : problems.joined(separator: "\n")
    }

    /// Reads the list of qBittorrent's official plugins and their versions.
    func checkOfficial() async -> String? {
        isBusy = true
        defer { isBusy = false }
        guard let url = URL(string: Self.officialFolder + "versions.txt"),
              let (data, response) = try? await ProxyConfiguration.session(for: \.forGeneral).data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return "The list of official plugins can\u{2019}t be reached." }
        var found: [String: String] = [:]
        for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: ":").map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2, !parts[0].hasPrefix("#") { found[parts[0]] = parts[1] }
        }
        official = found
        return nil
    }

    /// Official plugins that are missing here or newer there.
    var available: [String] {
        official.filter { id, version in
            guard let installed = plugins.first(where: { $0.id == id }) else { return true }
            return installed.version.compare(version, options: .numeric) == .orderedAscending
        }.keys.sorted()
    }

    func installOfficial(_ ids: [String]) async -> String? {
        await install(ids.compactMap { URL(string: Self.officialFolder + $0 + ".py") })
    }

    // MARK: Searching

    @discardableResult
    func search(_ words: String, category: String, plugins chosen: Set<String>? = nil) -> SearchJob? {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        var used = plugins.filter { plugin in
            (chosen?.contains(plugin.id) ?? plugin.isEnabled) && (category == "all" || plugin.categories.contains(category))
        }
        // Alone it still runs: its row then says how to set it up.
        let ready = used.filter { !needsSetup($0.id) }
        if !ready.isEmpty { used = ready }
        guard !words.isEmpty, !used.isEmpty else { return nil }
        let job = SearchJob(id: nextJob, words: words, category: category)
        nextJob += 1
        jobs.append(job)
        job.start(used, store: self)
        return job
    }

    func close(_ id: SearchJob.ID) {
        jobs.first { $0.id == id }?.stop()
        jobs.removeAll { $0.id == id }
    }

    /// What to open for a result. Some sites need their plugin to fetch the torrent file.
    func source(of result: SearchResult) async -> URL? {
        if result.link.lowercased().hasPrefix("magnet:") { return URL(string: result.link) }
        if let answer = await output(["download", file(result.plugin).path, result.link]) {
            let text = answer.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.lowercased().hasPrefix("magnet:") { return URL(string: String(text.prefix { !$0.isWhitespace })) }
            if let end = text.range(of: ".torrent ") { return URL(fileURLWithPath: String(text[..<end.lowerBound]) + ".torrent") }
        }
        return URL(string: result.link).flatMap { AppModel.isWebAddress($0.absoluteString) ? $0 : nil }
    }
}
