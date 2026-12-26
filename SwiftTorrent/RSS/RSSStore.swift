import Foundation
import Observation

struct RSSFeed: Identifiable, Equatable {
    var id = UUID().uuidString.lowercased()
    var url: String
    /// "Folder\Subfolder\Name", as qBittorrent writes it.
    var path: String
    var articles: [RSSArticle] = []
    var isLoading = false
    var error: String?
    var updated: Date?

    var name: String { path.components(separatedBy: "\\").last ?? path }
    var folder: String { path.components(separatedBy: "\\").dropLast().joined(separator: "\\") }
    var unread: Int { articles.count { !$0.isRead } }
}

/// The feeds, their articles, and the rules that download from them.
@MainActor
@Observable
final class RSSStore {
    private(set) var feeds: [RSSFeed] = []
    private(set) var folders: [String] = []
    private(set) var rules: [RSSRule] = []

    /// Adds what a rule accepted.
    @ObservationIgnored var download: (String, AddOptions) -> Void = { _, _ in }
    @ObservationIgnored var log: (String, LogEntry.Level) -> Void = { _, _ in }

    @ObservationIgnored private let folder = AppFolders.folder("rss")
    @ObservationIgnored private var feedsFile: URL { folder.appendingPathComponent("feeds.json") }
    @ObservationIgnored private var rulesFile: URL { folder.appendingPathComponent("download_rules.json") }
    @ObservationIgnored private var lastRequest: [String: Date] = [:]

    static var isEnabled: Bool { TorrentSettings.flag("rssEnabled", true) }
    static var downloadsAutomatically: Bool { TorrentSettings.flag("rssAutoDownload", false) }
    static var refreshMinutes: Int { max(1, TorrentSettings.number("rssRefreshMinutes", 30)) }
    static var maxArticles: Int { max(1, TorrentSettings.number("rssMaxArticles", 50)) }

    var unread: Int { feeds.reduce(0) { $0 + $1.unread } }

    init() {
        load(from: folder)
        for index in feeds.indices { feeds[index].articles = readArticles(feeds[index].id) }
    }

    func feed(_ id: RSSFeed.ID) -> RSSFeed? { feeds.first { $0.id == id } }

    // MARK: Reading and writing

    private func load(from source: URL) {
        if let data = try? Data(contentsOf: source.appendingPathComponent("feeds.json")),
           let tree = try? JSONSerialization.jsonObject(with: data) as? [String: Any] { read(tree, in: "") }
        if let data = try? Data(contentsOf: source.appendingPathComponent("download_rules.json")) { _ = importRules(data) }
    }

    private func read(_ tree: [String: Any], in parent: String) {
        for (name, value) in tree.sorted(by: { $0.key.localizedStandardCompare($1.key) == .orderedAscending }) {
            let path = parent.isEmpty ? name : parent + "\\" + name
            if let url = value as? String {
                addKnown(RSSFeed(url: url.isEmpty ? name : url, path: path))
            } else if let item = value as? [String: Any] {
                if let url = item["url"] as? String {
                    var feed = RSSFeed(url: url, path: path)
                    if let id = item["uid"] as? String { feed.id = id.trimmingCharacters(in: CharacterSet(charactersIn: "{}")) }
                    addKnown(feed)
                } else {
                    if !folders.contains(path) { folders.append(path) }
                    read(item, in: path)
                }
            }
        }
    }

    private func addKnown(_ feed: RSSFeed) { if !feeds.contains(where: { $0.url == feed.url }) { feeds.append(feed) } }

    private func save() {
        func tree(in parent: String) -> [String: Any] {
            var level: [String: Any] = [:]
            for path in folders where Self.parent(of: path) == parent { level[Self.name(of: path)] = tree(in: path) }
            for feed in feeds where feed.folder == parent { level[feed.name] = ["uid": "{\(feed.id)}", "url": feed.url] }
            return level
        }
        write(tree(in: ""), to: feedsFile)
        write(Dictionary(uniqueKeysWithValues: rules.map { ($0.name, $0.json) }), to: rulesFile)
    }

    private func write(_ object: [String: Any], to url: URL) {
        try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]).write(to: url, options: .atomic)
    }

    private func articlesFile(_ id: RSSFeed.ID) -> URL { folder.appendingPathComponent("articles-\(id).json") }

    private func readArticles(_ id: RSSFeed.ID) -> [RSSArticle] {
        (try? Data(contentsOf: articlesFile(id))).flatMap { try? JSONDecoder().decode([RSSArticle].self, from: $0) } ?? []
    }

    private func saveArticles(_ feed: RSSFeed) {
        try? JSONEncoder().encode(feed.articles).write(to: articlesFile(feed.id), options: .atomic)
    }

    static func parent(of path: String) -> String { path.components(separatedBy: "\\").dropLast().joined(separator: "\\") }
    static func name(of path: String) -> String { path.components(separatedBy: "\\").last ?? path }

    // MARK: Feeds and folders

    @discardableResult
    func addFeed(_ url: String, in folder: String = "") -> RSSFeed.ID? {
        let url = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty, !feeds.contains(where: { $0.url == url }) else { return nil }
        let name = uniqueName(url.replacingOccurrences(of: "\\", with: "/"), in: folder)
        let feed = RSSFeed(url: url, path: folder.isEmpty ? name : folder + "\\" + name)
        feeds.append(feed)
        save()
        refresh([feed.id])
        return feed.id
    }

    func addFolder(_ name: String, in parent: String = "") {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\\", with: "/")
        guard !name.isEmpty else { return }
        let path = parent.isEmpty ? name : parent + "\\" + name
        guard !folders.contains(path) else { return }
        folders.append(path)
        folders.sort { $0.localizedStandardCompare($1) == .orderedAscending }
        save()
    }

    private func uniqueName(_ name: String, in folder: String) -> String {
        let taken = Set(feeds.filter { $0.folder == folder }.map(\.name))
        var result = name, number = 2
        while taken.contains(result) { result = "\(name) (\(number))"; number += 1 }
        return result
    }

    func renameFeed(_ id: RSSFeed.ID, to name: String) {
        guard let index = feeds.firstIndex(where: { $0.id == id }) else { return }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\\", with: "/")
        guard !name.isEmpty, name != feeds[index].name else { return }
        let folder = feeds[index].folder, unique = uniqueName(name, in: folder)
        feeds[index].path = folder.isEmpty ? unique : folder + "\\" + unique
        save()
    }

    func moveFeed(_ id: RSSFeed.ID, to folder: String) {
        guard let index = feeds.firstIndex(where: { $0.id == id }), feeds[index].folder != folder else { return }
        let name = uniqueName(feeds[index].name, in: folder)
        feeds[index].path = folder.isEmpty ? name : folder + "\\" + name
        save()
    }

    func setURL(_ id: RSSFeed.ID, _ url: String) {
        guard let index = feeds.firstIndex(where: { $0.id == id }), !url.isEmpty else { return }
        let old = feeds[index].url
        feeds[index].url = url
        for rule in rules.indices { rules[rule].feeds = rules[rule].feeds.map { $0 == old ? url : $0 } }
        save()
        refresh([id])
    }

    func removeFeeds(_ ids: Set<RSSFeed.ID>) {
        for id in ids { try? FileManager.default.removeItem(at: articlesFile(id)) }
        feeds.removeAll { ids.contains($0.id) }
        save()
    }

    /// Removes a folder with everything in it.
    func removeFolder(_ path: String) {
        let inside = { (other: String) in other == path || other.hasPrefix(path + "\\") }
        removeFeeds(Set(feeds.filter { inside($0.folder) }.map(\.id)))
        folders.removeAll(where: inside)
        save()
    }

    func markRead(_ articles: Set<RSSArticle.ID>, in id: RSSFeed.ID, read: Bool = true) {
        guard let index = feeds.firstIndex(where: { $0.id == id }) else { return }
        for article in feeds[index].articles.indices where articles.contains(feeds[index].articles[article].id) {
            feeds[index].articles[article].isRead = read
        }
        saveArticles(feeds[index])
    }

    func markAllRead(_ ids: Set<RSSFeed.ID>) {
        for feed in feeds where ids.contains(feed.id) { markRead(Set(feed.articles.map(\.id)), in: feed.id) }
    }

    // MARK: Refreshing

    /// Called every few seconds; looks which feeds are due.
    func refreshIfDue() {
        guard Self.isEnabled else { return }
        let limit = Date.now.addingTimeInterval(-TimeInterval(Self.refreshMinutes) * 60)
        refresh(Set(feeds.filter { ($0.updated ?? .distantPast) < limit && !$0.isLoading }.map(\.id)))
    }

    func refreshAll() { refresh(Set(feeds.map(\.id))) }

    func refresh(_ ids: Set<RSSFeed.ID>) {
        for index in feeds.indices where ids.contains(feeds[index].id) && !feeds[index].isLoading {
            feeds[index].isLoading = true
            feeds[index].updated = .now
            let feed = feeds[index]
            guard let url = URL(string: feed.url) else { finish(feed.id, .failure(URLError(.badURL))); continue }
            // Several feeds of one site are asked for one after the other.
            let host = url.host ?? "", pause = TimeInterval(TorrentSettings.number("rssFetchDelay", 2))
            let start = max(Date.now, (lastRequest[host] ?? .distantPast).addingTimeInterval(pause))
            lastRequest[host] = start
            Task {
                do {
                    try await Task.sleep(for: .seconds(max(0, start.timeIntervalSinceNow)))
                    var request = URLRequest(url: url, cachePolicy: .reloadRevalidatingCacheData, timeoutInterval: 30)
                    request.setValue("SwiftTorrent/1.0", forHTTPHeaderField: "User-Agent")
                    let (data, response) = try await ProxyConfiguration.session(for: \.forRSS).data(for: request)
                    if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { throw URLError(.badServerResponse) }
                    finish(feed.id, .success(try FeedParser.parse(data)))
                } catch {
                    finish(feed.id, .failure(error))
                }
            }
        }
    }

    private func finish(_ id: RSSFeed.ID, _ result: Result<ParsedFeed, Error>) {
        guard let index = feeds.firstIndex(where: { $0.id == id }) else { return }
        feeds[index].isLoading = false
        switch result {
        case .failure(let error):
            feeds[index].error = error.localizedDescription
            log("The feed \u{201C}\(feeds[index].name)\u{201D} couldn\u{2019}t be read. \(error.localizedDescription)", .warning)
        case .success(let parsed):
            feeds[index].error = nil
            // Named after its address until it says what it is called.
            if feeds[index].name.hasPrefix(feeds[index].url.replacingOccurrences(of: "\\", with: "/")), !parsed.title.isEmpty {
                renameFeed(id, to: parsed.title)
            }
            let known = Set(feeds[index].articles.map(\.id))
            var seen = known
            let new = parsed.articles.filter { seen.insert($0.id).inserted }
            guard !new.isEmpty else { return }
            feeds[index].articles = Array((feeds[index].articles + new).sorted { $0.date > $1.date }.prefix(Self.maxArticles))
            saveArticles(feeds[index])
            if Self.downloadsAutomatically { applyRules(to: id) }
        }
    }

    // MARK: Rules

    /// Runs the rules over what hasn't been read yet, oldest first.
    func applyRules(to id: RSSFeed.ID) {
        guard let feed = feed(id) else { return }
        var changed = false
        for article in feed.articles.reversed() where !article.isRead && !article.torrentURL.isEmpty {
            guard let index = rules.firstIndex(where: { $0.isEnabled && $0.feeds.contains(feed.url) && $0.accepts(article) }) else { continue }
            rules[index].noteMatch(article)
            changed = true
            let rule = rules[index]
            var options = AddOptions.defaults
            if !rule.category.isEmpty { options.category = rule.category }
            options.tags = rule.tags
            if !rule.savePath.isEmpty { options.savePath = rule.savePath; options.isAutoManaged = false }
            if let stopped = rule.addStopped { options.startStopped = stopped }
            if let layout = rule.layout { options.contentLayout = layout }
            log("\u{201C}\(article.title)\u{201D} is downloaded by the rule \u{201C}\(rule.name)\u{201D}.", .normal)
            download(article.torrentURL, options)
            markRead([article.id], in: id)
        }
        if changed { save() }
    }

    func applyRulesToAll() { feeds.map(\.id).forEach(applyRules) }

    func setRules(_ new: [RSSRule]) {
        rules = new.sorted { ($0.priority, $0.name.lowercased()) < ($1.priority, $1.name.lowercased()) }
        save()
        if Self.downloadsAutomatically { applyRulesToAll() }
    }

    func matches(_ rule: RSSRule) -> [(feed: String, article: RSSArticle)] {
        // A rule being edited shows what it would take, whatever it has taken already.
        var rule = rule
        rule.matchedEpisodes = []
        rule.lastMatch = nil
        return feeds.filter { rule.feeds.contains($0.url) }.flatMap { feed in feed.articles.filter(rule.accepts).map { (feed.name, $0) } }
    }

    /// Takes rules from a file written here or by qBittorrent. Returns how many are new.
    @discardableResult
    func importRules(_ data: Data) -> Int? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let new = json.compactMap { name, value in (value as? [String: Any]).map { RSSRule(name: name, json: $0) } }
            .filter { rule in !rules.contains { $0.name == rule.name } }
        rules = (rules + new).sorted { ($0.priority, $0.name.lowercased()) < ($1.priority, $1.name.lowercased()) }
        return new.count
    }

    func saveImported() { save() }

    var exportedRules: Data? {
        try? JSONSerialization.data(withJSONObject: Dictionary(uniqueKeysWithValues: rules.map { ($0.name, $0.json) }), options: [.prettyPrinted, .sortedKeys])
    }

    /// Takes over the feeds and rules of the original qBittorrent. Returns how many feeds and rules came along.
    /// With `rulesOff` the new rules don't start to download when automatic downloading is on already.
    @discardableResult
    func importFromQBittorrent(_ source: URL, rulesOff: Bool = false) -> (feeds: Int, rules: Int) {
        let before = (feeds.count, rules.count), known = Set(rules.map(\.name))
        load(from: source)
        if rulesOff, Self.downloadsAutomatically {
            for index in rules.indices where !known.contains(rules[index].name) { rules[index].isEnabled = false }
        }
        save()
        refreshIfDue()
        return (feeds.count - before.0, rules.count - before.1)
    }
}
