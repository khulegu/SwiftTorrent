import CoreTransferable
import Foundation
import UniformTypeIdentifiers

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
    var webSeeds: [String] = []
    /// Fetched only for the torrent shown in the detail panel.
    var pieceMap = PieceMap()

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

    var inactiveSeedTimeLimit: Int?    // minutes without a transfer
    var limitAction: ShareLimitAction? // nil = follow the global setting

    /// The hash the engine knows it by.
    var hash = ""
    var contentName = ""           // its one file or folder in the save path; "" when unknown or several
    /// The same place, as a remote server gives it. It may have Windows paths.
    var serverContentPath = ""
    var fileCount = 0
    var hasMetadata = true
    var isPrivate = false
    /// Servers before qBittorrent 5 don't say whether a torrent is private.
    var knowsPrivacy = true
    var isForced = false           // running outside the queue
    var superSeeding = false
    var isAutoManaged = false      // its category decides where it is saved
    var usesDHT = true
    var usesPeX = true
    var usesLSD = true
    /// Where it goes once complete, when that isn't where it is now.
    var finishPath: String?
    /// The way there failed. It is tried again now and then.
    var couldNotMove = false
    var sizeWanted: Int64 = 0
    var sessionDownloaded: Int64 = 0
    var sessionUploaded: Int64 = 0
    var activeTime = 0             // seconds
    var idleSeconds: Int?          // since the last byte in or out; nil = none since the app started
    var lastSeenComplete: Date?
    var lastActivity: Date?
    var nextAnnounce = 0           // seconds
    var currentTracker = ""
    var errorText = ""

    /// Whether each file's first and last pieces are prioritized (preview-friendly).
    var firstLastPiece = false

    /// Where the content is on disk: the file, or the folder that holds the files. Falls back
    /// to the save path when the files sit in it directly or aren't known yet.
    var contentPath: String {
        if !serverContentPath.isEmpty { return serverContentPath }
        return contentName.isEmpty || savePath.isEmpty ? savePath : (savePath as NSString).appendingPathComponent(contentName)
    }

    /// The folder it belongs in, whether it is there already or not.
    var finalPath: String { finishPath ?? savePath }

    var isActive: Bool { downloadSpeed > 0 || uploadSpeed > 0 }
    var remaining: Int64 { max(0, Int64(Double(size) * (1 - min(max(progress, 0), 1)))) }

    var seedsLabel: String { "\(seedsConnected) (\(seedsTotal))" }
    var peersLabel: String { "\(peersConnected) (\(peersTotal))" }

    // Comparable projections so every table column can share one KeyPathComparator type.
    var statusSort: String { statusLabel }
    var stateSort: StateOrder { StateOrder(state: state.shortName, progress: progress) }
    /// The one speed of the Minimal table: the download while there is one, and the upload after that.
    var shownSpeed: Int64 { downloadSpeed > 0 ? downloadSpeed : uploadSpeed }
    var etaSort: Int { eta ?? .max }
    var queueLabel: String { queuePosition >= 0 ? "\(queuePosition + 1)" : "" }
    var queueSort: Int { queuePosition >= 0 ? queuePosition : .max }
    var tagsLabel: String { tags.joined(separator: ", ") }
    var statusLabel: String { isForced && !state.isPaused ? "[F] " + state.displayName : state.displayName }
    /// The ratio per month of activity: what tells a popular torrent from an old one.
    var popularity: Double { activeTime > 0 ? ratio / (Double(activeTime) / 2_592_000) : 0 }
    var lastSeenSort: Date { lastSeenComplete ?? .distantPast }
    var lastActivitySort: Date { lastActivity ?? .distantPast }
    var privateLabel: String { hasMetadata ? (isPrivate ? "Yes" : "No") : "" }
    /// Without the files that aren't downloaded.
    var selectedSize: Int64 { sizeWanted > 0 ? sizeWanted : size }
    var completedBytes: Int64 { selectedSize - max(0, Int64(Double(selectedSize) * (1 - min(max(progress, 0), 1)))) }
    var ratioLimitSort: Double { ratioLimit ?? -2 }
    var ratioLimitLabel: String { ratioLimit.map { $0 < 0 ? "∞" : Format.ratio($0) } ?? "" }
    var incompletePath: String { finishPath == nil ? "" : savePath }
    var completedSort: Date { completedOn ?? .distantPast }
}

/// What happens to a torrent that has reached its share limit.
enum ShareLimitAction: Int, CaseIterable, Identifiable, Codable {
    case stop, remove, removeWithFiles, superSeed
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .stop: "Stop the torrent"
        case .remove: "Remove the torrent"
        case .removeWithFiles: "Remove the torrent and its files"
        case .superSeed: "Turn on super seeding"
        }
    }
}

/// A row dragged from the list onto a category or a tag.
struct TorrentDrag: Codable, Transferable {
    var id: Torrent.ID

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: UTType(exportedAs: "com.khulegu.swifttorrent.row"))
    }
}
