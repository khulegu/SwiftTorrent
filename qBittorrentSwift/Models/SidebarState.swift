import Foundation

/// A row of the sidebar.
enum SidebarSelection: Hashable {
    case status(StatusFilter)
    case categoryAll
    case uncategorized
    case category(String)
    case tagAll
    case untagged
    case tag(String)
    case trackerAll
    case trackerless
    case trackerError
    case tracker(String)
    // Not lists of torrents: these fill the window with something else.
    case search
    case rss

    enum Group: CaseIterable { case page, status, category, tag, tracker }

    var group: Group {
        switch self {
        case .search, .rss: .page
        case .status: .status
        case .categoryAll, .uncategorized, .category: .category
        case .tagAll, .untagged, .tag: .tag
        case .trackerAll, .trackerless, .trackerError, .tracker: .tracker
        }
    }

    var title: String {
        switch self {
        case .status(let filter): filter.label
        case .categoryAll, .tagAll, .trackerAll: "All"
        case .uncategorized: "Uncategorized"
        case .untagged: "Untagged"
        case .trackerless: "Without Trackers"
        case .trackerError: "Tracker Errors"
        case .search: "Search"
        case .rss: "RSS"
        case .category(let name), .tag(let name), .tracker(let name): name
        }
    }
}

/// What the sidebar shows. As in qBittorrent, every section keeps its own choice and a torrent has
/// to fit all of them, so "Stalled" and "Movies" can be on together.
struct SidebarState: Equatable {
    /// Search or RSS, while one of them fills the window. The filters are kept for the way back.
    private(set) var page: SidebarSelection?
    private(set) var status = SidebarSelection.status(.all)
    private(set) var category = SidebarSelection.categoryAll
    private(set) var tag = SidebarSelection.tagAll
    private(set) var tracker = SidebarSelection.trackerAll
    /// The section the arrow keys move in.
    private var lastGroup = SidebarSelection.Group.status

    var filters: [SidebarSelection] { [status, category, tag, tracker] }
    /// The highlighted rows.
    var rows: Set<SidebarSelection> { page.map { [$0] } ?? Set(filters) }
    /// The filters that hide something.
    var active: [SidebarSelection] { filters.filter { ![.status(.all), .categoryAll, .tagAll, .trackerAll].contains($0) } }

    var title: String {
        if let page { return page.title }
        return active.isEmpty ? "All Torrents" : active.map(\.title).joined(separator: ", ")
    }

    mutating func choose(_ row: SidebarSelection) {
        lastGroup = row.group
        page = nil
        switch row.group {
        case .page: page = row
        case .status: status = row
        case .category: category = row
        case .tag: tag = row
        case .tracker: tracker = row
        }
    }

    /// Sets the row's section back to All, if that row is the chosen one.
    mutating func clear(_ row: SidebarSelection) {
        if row == status { status = .status(.all) }
        if row == category { category = .categoryAll }
        if row == tag { tag = .tagAll }
        if row == tracker { tracker = .trackerAll }
        if row == page { page = nil }
    }

    mutating func showAll() { self = SidebarState() }

    /// The arrow keys: the next or previous row of the section used last.
    /// - Parameter order: every row of the sidebar, from top to bottom.
    mutating func move(by step: Int, in order: [SidebarSelection]) {
        let group = order.filter { $0.group == lastGroup }
        guard let index = group.firstIndex(where: rows.contains) else { return }
        if group.indices.contains(index + step) {
            choose(group[index + step])
        } else if lastGroup == .page, step > 0 {
            choose(status)
        }
    }

    /// Turns what the list made of a click into a choice. A click selects only its own row, and
    /// with Command it adds or removes one.
    mutating func apply(_ selected: Set<SidebarSelection>, isCommandClick: Bool) {
        let added = selected.subtracting(rows), removed = rows.subtracting(selected)
        if added.count == 1, let row = added.first {
            choose(row)
        } else if added.isEmpty, isCommandClick, removed.count == 1, let row = removed.first {
            clear(row)
        }
    }
}
