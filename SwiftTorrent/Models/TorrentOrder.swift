import Foundation

/// Sorts the torrents, and remembers how. Their numbers change every second but their order hardly
/// does, and a list that is almost in order is sorted quickly.
struct TorrentOrder {
    private var ids: [Torrent.ID] = []
    private var order: [Int] = []

    mutating func sorted(_ torrents: [Torrent], by comparators: [KeyPathComparator<Torrent>]) -> [Torrent] {
        let now = torrents.map(\.id)
        if now != ids {
            ids = now
            order = Array(torrents.indices)
        }
        order.sort { a, b in
            for comparator in comparators {
                switch comparator.compare(torrents[a], torrents[b]) {
                case .orderedAscending: return true
                case .orderedDescending: return false
                case .orderedSame: continue
                }
            }
            return a < b
        }
        return order.map { torrents[$0] }
    }
}
