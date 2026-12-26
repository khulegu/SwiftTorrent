import Foundation

/// View > Group By. As in Finder, `Use Groups` goes between none and the last choice.
enum TorrentGrouping: String, CaseIterable, Identifiable {
    case none, status, category, tracker, dateAdded

    var id: Self { self }
    var label: String {
        switch self {
        case .none: "None"
        case .status: "Status"
        case .category: "Category"
        case .tracker: "Tracker"
        case .dateAdded: "Date Added"
        }
    }

    /// The torrents keep their order inside a group.
    func groups(of torrents: [Torrent], now: Date = .now) -> [TorrentGroup] {
        Dictionary(grouping: torrents) { place(of: $0, now: now) }
            .sorted { $0.key.isBefore($1.key) }
            .map { TorrentGroup(id: "\(rawValue)/\($0.key.name)", name: $0.key.name, torrents: $0.value) }
    }

    private struct Place: Hashable {
        let rank: Int, name: String

        func isBefore(_ other: Place) -> Bool {
            if rank != other.rank { return rank < other.rank }
            return name.localizedStandardCompare(other.name) == .orderedAscending
        }
    }

    private func place(of torrent: Torrent, now: Date) -> Place {
        switch self {
        case .none: return Place(rank: 0, name: "")
        case .status:
            return switch torrent.state {
            case .downloadingMetadata, .downloading, .stalledDownloading, .queuedDownload: Place(rank: 0, name: "Downloading")
            case .uploading, .stalledUploading, .queuedUpload: Place(rank: 1, name: "Seeding")
            case .pausedDownload: Place(rank: 2, name: "Stopped")
            case .pausedUpload, .completed: Place(rank: 3, name: "Completed")
            case .checking, .moving: Place(rank: 4, name: "Checking and Moving")
            case .error: Place(rank: 5, name: "Errored")
            }
        case .category:
            return torrent.category.isEmpty ? Place(rank: 1, name: "Uncategorized") : Place(rank: 0, name: torrent.category)
        case .tracker:
            let host = torrent.trackers.lazy.compactMap { AppModel.trackerHost($0.url) }.first
            return host.map { Place(rank: 0, name: $0) } ?? Place(rank: 1, name: "No Tracker")
        case .dateAdded:
            return Self.day(torrent.addedOn, now: now)
        }
    }

    /// Like Finder: the last days, then the months of this year, then the years.
    private static func day(_ date: Date, now: Date) -> Place {
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case ...0: return Place(rank: 0, name: "Today")
        case 1: return Place(rank: 1, name: "Yesterday")
        case ...7: return Place(rank: 2, name: "Previous 7 Days")
        case ...30: return Place(rank: 3, name: "Previous 30 Days")
        default:
            let year = calendar.component(.year, from: date), month = calendar.component(.month, from: date)
            if year == calendar.component(.year, from: now) { return Place(rank: 20 - month, name: calendar.standaloneMonthSymbols[month - 1]) }
            return Place(rank: 10_000 - year, name: String(year))
        }
    }
}

struct TorrentGroup: Identifiable {
    let id: String
    let name: String
    let torrents: [Torrent]

    var downloadSpeed: Int64 { torrents.reduce(0) { $0 + $1.downloadSpeed } }
    var uploadSpeed: Int64 { torrents.reduce(0) { $0 + $1.uploadSpeed } }
}
