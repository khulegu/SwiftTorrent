import Foundation

struct Torrent: Identifiable {
    let id = UUID()
    var name: String
    var size: Int64
    var progress: Double
    var state: TorrentState

    var seedsConnected: Int
    var seedsTotal: Int
    var peersConnected: Int
    var peersTotal: Int

    var downloadSpeed: Int64
    var uploadSpeed: Int64
    var eta: Int?
    var ratio: Double
    var sequential = false

    var category: String
    var tags: [String]
    var addedOn: Date
    var completedOn: Date?
    var savePath: String

    var files: [TorrentFile]
    var trackers: [TrackerInfo]
    var peers: [Peer]

    /// Session-relative byte totals shown on the General tab.
    var downloaded: Int64
    var uploaded: Int64

    /// Distributed copies in the swarm (libtorrent's distributed_copies).
    var availability: Double = 0

    // Metadata for the General tab. Populated from libtorrent; default empty for mock data.
    var infoHashV1 = ""
    var infoHashV2 = ""
    var comment = ""
    var createdBy = ""
    var creationDate: Date?
    var pieceCount = 0
    var pieceLength: Int64 = 0
    var piecesHave = 0
    var wasted: Int64 = 0
    var connectionsCurrent = 0
    var connectionsLimit = 0
    var downloadLimit: Int64 = 0   // bytes/sec, 0 = unlimited
    var uploadLimit: Int64 = 0     // bytes/sec, 0 = unlimited

    var seedingTime: Int = 0       // seconds spent seeding
    var queuePosition: Int = -1    // 0-based; -1 when not queued (stopped / force-started)

    // Per-torrent seeding limit overrides. nil = follow the global setting; a value < 0
    // means "no limit" (overriding the global); >= 0 is an explicit limit.
    var ratioLimit: Double?
    var seedTimeLimit: Int?        // minutes

    /// Whether each file's first and last pieces are prioritized (preview-friendly).
    var firstLastPiece = false

    var isActive: Bool { downloadSpeed > 0 || uploadSpeed > 0 }
    var remaining: Int64 { max(0, Int64(Double(size) * (1 - min(max(progress, 0), 1)))) }

    var seedsLabel: String { "\(seedsConnected) (\(seedsTotal))" }
    var peersLabel: String { "\(peersConnected) (\(peersTotal))" }

    // Comparable projections so every table column can share one KeyPathComparator type.
    var statusSort: String { state.displayName }
    var etaSort: Int { eta ?? .max }
    var queueLabel: String { queuePosition >= 0 ? "\(queuePosition + 1)" : "" }
    var queueSort: Int { queuePosition >= 0 ? queuePosition : .max }
    var tagsLabel: String { tags.joined(separator: ", ") }
    var completedSort: Date { completedOn ?? .distantPast }
}
