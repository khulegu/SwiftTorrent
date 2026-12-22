import Foundation

/// How many torrents every row of the sidebar has, counted in one go. Compared with the last ones,
/// so that the sidebar is only drawn again when a number changes.
struct SidebarCounts: Equatable {
    private var all = 0
    private var statuses: [StatusFilter: Int] = [:]
    private var categories: [String: Int] = [:]
    private var tags: [String: Int] = [:]
    private var trackers: [String: Int] = [:]
    private var uncategorized = 0, untagged = 0, trackerless = 0, trackerError = 0

    init() {}

    init(_ torrents: [Torrent], nestsCategories: Bool) {
        all = torrents.count
        for filter in StatusFilter.allCases { statuses[filter] = torrents.count(where: filter.matches) }
        for torrent in torrents {
            if torrent.category.isEmpty { uncategorized += 1 } else { categories[torrent.category, default: 0] += 1 }
            if torrent.tags.isEmpty { untagged += 1 }
            for tag in torrent.tags { tags[tag, default: 0] += 1 }

            var hosts: Set<String> = [], hasTracker = false, hasError = false
            for tracker in torrent.trackers where !tracker.isPeerSource {
                hasTracker = true
                if tracker.status == .notWorking { hasError = true }
                if let host = AppModel.trackerHost(tracker.url) { hosts.insert(host) }
            }
            if !hasTracker { trackerless += 1 }
            if hasError { trackerError += 1 }
            for host in hosts { trackers[host, default: 0] += 1 }
        }
        guard nestsCategories else { return }
        // "Films" also counts what is in "Films/Old".
        for (name, count) in categories {
            var parent = name[...]
            while let slash = parent.lastIndex(of: "/") {
                parent = parent[..<slash]
                categories[String(parent), default: 0] += count
            }
        }
    }

    var trackerHosts: [String] { trackers.keys.sorted() }

    subscript(row: SidebarSelection) -> Int {
        switch row {
        case .status(let filter): statuses[filter] ?? 0
        case .categoryAll, .tagAll, .trackerAll: all
        case .uncategorized: uncategorized
        case .category(let name): categories[name] ?? 0
        case .untagged: untagged
        case .tag(let name): tags[name] ?? 0
        case .trackerless: trackerless
        case .trackerError: trackerError
        case .tracker(let host): trackers[host] ?? 0
        case .search, .rss: 0
        }
    }
}
