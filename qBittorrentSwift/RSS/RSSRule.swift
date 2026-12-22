import Foundation

/// Which new articles are downloaded by themselves. Kept in qBittorrent's own format, so rules
/// can be taken from it and given back.
struct RSSRule: Identifiable, Equatable {
    var name: String
    var isEnabled = true
    var priority = 0
    var usesRegex = false
    var mustContain = ""
    var mustNotContain = ""
    /// "1x2;8-15;30-;" — season 1, episodes 2, 8 to 15, and 30 or later.
    var episodeFilter = ""
    /// Takes every episode only once.
    var isSmart = false
    var feeds: [String] = []
    var ignoreDays = 0
    var lastMatch: Date?
    var matchedEpisodes: [String] = []
    var category = ""
    var tags: [String] = []
    var savePath = ""
    var addStopped: Bool?
    var layout: TorrentContentLayout?

    var id: String { name }

    // MARK: Matching

    func accepts(_ article: RSSArticle) -> Bool {
        matchesText(article.title) && matchesEpisode(article.title) && isPastIgnoreDays(article) && isNewEpisode(article.title)
    }

    private func matchesText(_ title: String) -> Bool {
        let wanted = expressions(mustContain), unwanted = expressions(mustNotContain)
        return (wanted.isEmpty || wanted.contains { matches(title, $0) }) && !unwanted.contains { matches(title, $0) }
    }

    /// One regular expression, or alternatives separated by | whose words must all be there.
    private func expressions(_ text: String) -> [String] {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return [] }
        return usesRegex ? [text] : text.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private func matches(_ title: String, _ expression: String) -> Bool {
        if usesRegex { return Self.search(expression, in: title) != nil }
        return expression.split(whereSeparator: \.isWhitespace).allSatisfy { word in
            let pattern = NSRegularExpression.escapedPattern(for: String(word))
                .replacingOccurrences(of: "\\*", with: ".*").replacingOccurrences(of: "\\?", with: ".")
            return Self.search(pattern, in: title) != nil
        }
    }

    /// The groups of the first match, the whole match first.
    static func search(_ pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
    }

    private func matchesEpisode(_ title: String) -> Bool {
        let filter = episodeFilter.replacingOccurrences(of: " ", with: "")
        guard !filter.isEmpty else { return true }
        guard let parts = Self.search("^(\\d{1,4})x(.+)$", in: filter), let season = Int(parts[1]) else { return false }
        guard let found = Self.search("(?:\\bs0?(\\d{1,4})[ ._-]?e|\\b0?(\\d{1,4})x)0*(\\d{1,4})(?!\\d)", in: title),
              let foundSeason = Int(found[1].isEmpty ? found[2] : found[1]), let episode = Int(found[3]) else { return false }
        return parts[2].split(separator: ";").contains { range in
            let ends = range.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
            if ends.count == 1 { return foundSeason == season && episode == ends[0] }
            guard let first = ends[0] else { return false }
            // "30-" goes on through the seasons after it.
            guard let last = ends[1] else { return foundSeason > season || (foundSeason == season && episode >= first) }
            return foundSeason == season && (first...max(first, last)).contains(episode)
        }
    }

    private func isPastIgnoreDays(_ article: RSSArticle) -> Bool {
        guard ignoreDays > 0, let lastMatch else { return true }
        return article.date > lastMatch.addingTimeInterval(TimeInterval(ignoreDays) * 86400)
    }

    // MARK: Smart filter

    static let defaultSmartFilters = ["s(\\d+)e(\\d+)", "(\\d+)x(\\d+)", "(\\d{4}[.\\-]\\d{1,2}[.\\-]\\d{1,2})", "(\\d{1,2}[.\\-]\\d{1,2}[.\\-]\\d{4})"]
    static var smartFilters: [String] {
        let own = TorrentSettings.lines("rssSmartFilters")
        return own.isEmpty ? defaultSmartFilters : own
    }

    /// "1x5" for S01E05, or the date of a daily show.
    static func episode(in title: String) -> String? {
        for filter in smartFilters {
            guard let groups = search(filter, in: title)?.dropFirst(), !groups.isEmpty else { continue }
            return groups.map { Int($0).map(String.init) ?? $0 }.joined(separator: "x")
        }
        return nil
    }

    private static func isRepack(_ title: String) -> Bool { search("\\b(?:repack|proper)\\d?\\b", in: title) != nil }

    private func isNewEpisode(_ title: String) -> Bool {
        guard isSmart, let episode = Self.episode(in: title) else { return true }
        guard matchedEpisodes.contains(episode) else { return true }
        // A better copy of something already downloaded, once.
        return TorrentSettings.flag("rssRepacks", true) && Self.isRepack(title) && !matchedEpisodes.contains(episode + "-REPACK")
    }

    mutating func noteMatch(_ article: RSSArticle) {
        lastMatch = article.date
        guard isSmart, let episode = Self.episode(in: article.title) else { return }
        if !matchedEpisodes.contains(episode) { matchedEpisodes.append(episode) }
        if Self.isRepack(article.title) { matchedEpisodes.append(episode + "-REPACK") }
    }

    // MARK: qBittorrent's format

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "dd MMM yyyy HH:mm:ss Z"
        return formatter
    }()
    private static let layouts = ["Original": TorrentContentLayout.original, "Subfolder": .subfolder, "NoSubfolder": .noSubfolder]

    init(name: String) { self.name = name }

    init(name: String, json: [String: Any]) {
        self.name = name
        isEnabled = json["enabled"] as? Bool ?? true
        priority = json["priority"] as? Int ?? 0
        usesRegex = json["useRegex"] as? Bool ?? false
        mustContain = json["mustContain"] as? String ?? ""
        mustNotContain = json["mustNotContain"] as? String ?? ""
        episodeFilter = json["episodeFilter"] as? String ?? ""
        isSmart = json["smartFilter"] as? Bool ?? false
        feeds = json["affectedFeeds"] as? [String] ?? []
        ignoreDays = json["ignoreDays"] as? Int ?? 0
        lastMatch = (json["lastMatch"] as? String).flatMap(Self.dateFormatter.date)
        matchedEpisodes = json["previouslyMatchedEpisodes"] as? [String] ?? []
        // Newer versions keep these in one group, older ones beside the rest.
        let torrent = json["torrentParams"] as? [String: Any] ?? [:]
        category = torrent["category"] as? String ?? json["assignedCategory"] as? String ?? ""
        tags = torrent["tags"] as? [String] ?? []
        savePath = torrent["save_path"] as? String ?? json["savePath"] as? String ?? ""
        addStopped = torrent["stopped"] as? Bool ?? json["addPaused"] as? Bool
        layout = (torrent["content_layout"] as? String ?? json["torrentContentLayout"] as? String).flatMap { Self.layouts[$0] }
    }

    var json: [String: Any] {
        var torrent: [String: Any] = ["category": category, "tags": tags, "save_path": savePath]
        if let addStopped { torrent["stopped"] = addStopped }
        let layoutName = Self.layouts.first { $0.value == layout }?.key
        if let layoutName { torrent["content_layout"] = layoutName }
        return ["enabled": isEnabled, "priority": priority, "useRegex": usesRegex, "mustContain": mustContain,
                "mustNotContain": mustNotContain, "episodeFilter": episodeFilter, "smartFilter": isSmart,
                "affectedFeeds": feeds, "ignoreDays": ignoreDays, "lastMatch": lastMatch.map(Self.dateFormatter.string) ?? "",
                "previouslyMatchedEpisodes": matchedEpisodes, "assignedCategory": category, "savePath": savePath,
                "addPaused": addStopped as Any? ?? NSNull(), "torrentContentLayout": layoutName as Any? ?? NSNull(), "torrentParams": torrent]
    }
}
