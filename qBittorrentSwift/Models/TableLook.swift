import Foundation

/// How much the list of torrents shows. Each look keeps its own columns, their order and their widths.
enum TableLook: String, CaseIterable, Identifiable {
    /// Long names and fewer columns: the state is in the progress bar, and there is one speed.
    case minimal
    /// Every number in its own column, as in qBittorrent.
    case expanded

    static let key = "tableLook"
    var id: Self { self }

    var label: String {
        switch self {
        case .minimal: "Minimal"
        case .expanded: "Expanded"
        }
    }

    /// The same order with the columns this look has: a column that isn't there gives it to the one in its place.
    func adapted(_ sort: [KeyPathComparator<Torrent>]) -> [KeyPathComparator<Torrent>] {
        sort.map { comparator in
            switch (self, comparator.keyPath) {
            case (.minimal, \Torrent.progress), (.minimal, \Torrent.statusSort): KeyPathComparator(\Torrent.stateSort, order: comparator.order)
            case (.minimal, \Torrent.downloadSpeed): KeyPathComparator(\Torrent.shownSpeed, order: comparator.order)
            case (.expanded, \Torrent.stateSort): KeyPathComparator(\Torrent.statusSort, order: comparator.order)
            case (.expanded, \Torrent.shownSpeed): KeyPathComparator(\Torrent.downloadSpeed, order: comparator.order)
            default: comparator
            }
        }
    }
}

/// Brings equal states together, and inside each the ones that are equally far.
struct StateOrder: Comparable {
    var state: String
    var progress: Double

    static func < (a: Self, b: Self) -> Bool { a.state == b.state ? a.progress < b.progress : a.state < b.state }
}
