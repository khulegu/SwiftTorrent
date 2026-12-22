import Foundation

/// Direction of a queue reorder action.
enum QueueMove { case top, up, down, bottom }

/// Session-wide counters shown in the bottom status bar.
struct SessionStats {
    var dhtNodes: Int
    var downloadSpeed: Int64
    var downloadSession: Int64
    var uploadSpeed: Int64
    var uploadSession: Int64

    static let zero = SessionStats(dhtNodes: 0, downloadSpeed: 0, downloadSession: 0, uploadSpeed: 0, uploadSession: 0)
}

/// How a torrent's files are laid out on disk relative to the save path. Mirrors
/// qBittorrent's "Torrent Content Layout"; applied at add time by rewriting file paths.
enum TorrentContentLayout: Int, CaseIterable, Identifiable {
    case original, subfolder, noSubfolder
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .original: "Original"
        case .subfolder: "Create subfolder"
        case .noSubfolder: "Don't create subfolder"
        }
    }
}

/// Options for adding a torrent, mirroring qBittorrent's "Add" dialog.
struct AddOptions {
    var savePath: String? = nil
    var startStopped = false
    var sequential = false
    var skipHashCheck = false
    var preallocate = false
    var category = ""
    var tags: [String] = []
    var filePriorities: [Int] = []   // per file: 0 skip, 4 normal; empty = all normal
    var contentLayout: TorrentContentLayout = .original
}

/// One file in a parsed torrent, shown in the Add dialog's file picker.
struct AddFile: Identifiable {
    let id = UUID()
    var path: String
    var size: Int64
    var name: String { (path as NSString).lastPathComponent }
}

/// What a magnet/.torrent resolves to before adding — drives the Add dialog's info panel
/// and file list, and lets the UI detect a duplicate (qBittorrent's merge-trackers prompt).
struct AddInspection {
    var infoHash: String
    var name: String
    var trackers: [String]
    var existingID: Torrent.ID?   // non-nil when the torrent is already in the list
    var hasMetadata: Bool = false
    var infoHashV1: String = ""
    var infoHashV2: String = ""
    var totalSize: Int64 = 0
    var comment: String = ""
    var creationDate: Date?
    var files: [AddFile] = []
}

/// App-level settings persisted in UserDefaults. The keys match the `@AppStorage` keys in
/// the Preferences panes, and the defaults here must match the defaults declared there.
enum TorrentSettings {
    private static let defaults = UserDefaults.standard
    private static func int(_ key: String, _ fallback: Int) -> Int {
        defaults.object(forKey: key) == nil ? fallback : defaults.integer(forKey: key)
    }
    private static func bool(_ key: String, _ fallback: Bool) -> Bool {
        defaults.object(forKey: key) == nil ? fallback : defaults.bool(forKey: key)
    }

    static var downloadPath: String {
        let stored = defaults.string(forKey: "downloadPath") ?? ""
        return stored.isEmpty ? (NSHomeDirectory() as NSString).appendingPathComponent("Downloads/QbittorrentSwift") : stored
    }

    // Speed
    static var globalDownloadKiB: Int { int("globalDownloadKiB", 0) }
    static var globalUploadKiB: Int { int("globalUploadKiB", 0) }
    static var altDownloadKiB: Int { int("altDownloadKiB", 50) }
    static var altUploadKiB: Int { int("altUploadKiB", 10) }
    static var useAltSpeedLimits: Bool { bool("useAltSpeedLimits", false) }
    // What the rate limits apply to (qBittorrent defaults: both on).
    static var rateLimitOverhead: Bool { bool("rateLimitOverhead", true) }
    static var rateLimitUTP: Bool { bool("rateLimitUTP", true) }
    static var rateLimitLAN: Bool { bool("rateLimitLAN", false) }   // qB default: LAN not limited

    // Connection
    static var listenPort: Int { int("listenPort", 6881) }
    static var portForwarding: Bool { bool("portForwarding", true) }
    static var maxConnections: Int { int("maxConnections", 200) }
    static var maxUploads: Int { int("maxUploads", 4) }

    // BitTorrent
    static var enableDHT: Bool { bool("enableDHT", true) }
    static var enableLSD: Bool { bool("enableLSD", true) }
    static var encryptionMode: Int { int("encryptionMode", 0) }   // 0 prefer, 1 require, 2 disable
    static var anonymousMode: Bool { bool("anonymousMode", false) }

    // Seeding limits — when enabled, a torrent is auto-paused once it reaches the limit.
    static var maxRatioEnabled: Bool { bool("maxRatioEnabled", false) }
    static var maxRatio: Double {
        defaults.object(forKey: "maxRatio") == nil ? 2.0 : defaults.double(forKey: "maxRatio")
    }
    static var maxSeedingMinutesEnabled: Bool { bool("maxSeedingMinutesEnabled", false) }
    static var maxSeedingMinutes: Int { int("maxSeedingMinutes", 1440) }

    // Queueing
    static var queueingEnabled: Bool { bool("queueingEnabled", true) }
    static var maxActiveDownloads: Int { int("maxActiveDownloads", 3) }
    static var maxActiveUploads: Int { int("maxActiveUploads", 3) }
    static var maxActiveTotal: Int { int("maxActiveTotal", 5) }

    // Downloads
    static var addStopped: Bool { bool("addStopped", false) }
    static var preallocate: Bool { bool("preallocate", false) }
    static var defaultContentLayout: Int { int("defaultContentLayout", 0) }   // 0 Original, 1 Subfolder, 2 NoSubfolder
    static var defaultCategory: String { defaults.string(forKey: "defaultCategory") ?? "" }
    static var lastSavePath: String { defaults.string(forKey: "lastSavePath") ?? "" }
}

/// The boundary between the UI and whatever actually moves bytes. Core requirements have
/// no defaults; management actions default to no-ops so `MockTorrentEngine` need not
/// implement them. Implementations must invoke `onChange` on the main thread.
protocol TorrentEngine: AnyObject {
    var torrents: [Torrent] { get }
    var speedHistory: [SpeedSample] { get }
    var stats: SessionStats { get }
    var onChange: (() -> Void)? { get set }

    func start()

    func addMagnet(_ uri: String)
    func pause(_ id: Torrent.ID)
    func resume(_ id: Torrent.ID)
    func remove(_ id: Torrent.ID, deleteFiles: Bool)

    func toggleFileSelection(torrentID: Torrent.ID, fileID: TorrentFile.ID)
    func setAllFiles(torrentID: Torrent.ID, selected: Bool)
    func setFilePriority(torrentID: Torrent.ID, fileID: TorrentFile.ID, priority: FilePriority)
    func renameFile(torrentID: Torrent.ID, fileID: TorrentFile.ID, newName: String)

    // Management — defaulted below.
    func addTorrent(_ source: String, isFile: Bool, options: AddOptions)
    func forceStart(_ id: Torrent.ID)
    func forceRecheck(_ id: Torrent.ID)
    func forceReannounce(_ id: Torrent.ID)
    func setLocation(_ id: Torrent.ID, path: String)
    func renameTorrent(_ id: Torrent.ID, name: String)
    func setSequential(_ id: Torrent.ID, enabled: Bool)
    func setDownloadLimit(_ id: Torrent.ID, bytesPerSecond: Int)
    func setUploadLimit(_ id: Torrent.ID, bytesPerSecond: Int)
    func setCategory(_ id: Torrent.ID, category: String)
    func setTags(_ id: Torrent.ID, tags: [String])
    func magnetLink(for id: Torrent.ID) -> String?
    func reloadSettings()
    func inspect(_ source: String, isFile: Bool) -> AddInspection?
    func mergeTrackers(_ id: Torrent.ID, trackers: [String])

    /// The torrent whose expensive details (peer list) should be fetched each poll — the one
    /// shown in the detail panel. nil means fetch nothing extra.
    func setDetailFocus(_ id: Torrent.ID?)

    // Per-torrent seeding limit overrides. nil = follow global; < 0 = no limit.
    func setRatioLimit(_ id: Torrent.ID, ratio: Double?)
    func setSeedTimeLimit(_ id: Torrent.ID, minutes: Int?)

    func setFirstLastPiece(_ id: Torrent.ID, enabled: Bool)
    @discardableResult func exportTorrent(_ id: Torrent.ID, to path: String) -> Bool
    func setCategoryPath(_ name: String, path: String)
    func categoryPath(_ name: String) -> String?

    // Category registry (categories can exist with no torrents, like qBittorrent).
    func createCategory(_ name: String)
    func deleteCategory(_ name: String)
    func allCategoryNames() -> [String]

    func queueMove(_ id: Torrent.ID, _ move: QueueMove)
}

extension TorrentEngine {
    func addTorrent(_ source: String, isFile: Bool, options: AddOptions) { if !isFile { addMagnet(source) } }
    func forceStart(_ id: Torrent.ID) { resume(id) }
    func forceRecheck(_ id: Torrent.ID) {}
    func forceReannounce(_ id: Torrent.ID) {}
    func setLocation(_ id: Torrent.ID, path: String) {}
    func renameTorrent(_ id: Torrent.ID, name: String) {}
    func setSequential(_ id: Torrent.ID, enabled: Bool) {}
    func setDownloadLimit(_ id: Torrent.ID, bytesPerSecond: Int) {}
    func setUploadLimit(_ id: Torrent.ID, bytesPerSecond: Int) {}
    func setCategory(_ id: Torrent.ID, category: String) {}
    func setTags(_ id: Torrent.ID, tags: [String]) {}
    func magnetLink(for id: Torrent.ID) -> String? { nil }
    func reloadSettings() {}
    func inspect(_ source: String, isFile: Bool) -> AddInspection? { nil }
    func mergeTrackers(_ id: Torrent.ID, trackers: [String]) {}
    func setDetailFocus(_ id: Torrent.ID?) {}
    func setRatioLimit(_ id: Torrent.ID, ratio: Double?) {}
    func setSeedTimeLimit(_ id: Torrent.ID, minutes: Int?) {}
    func setFirstLastPiece(_ id: Torrent.ID, enabled: Bool) {}
    @discardableResult func exportTorrent(_ id: Torrent.ID, to path: String) -> Bool { false }
    func setCategoryPath(_ name: String, path: String) {}
    func categoryPath(_ name: String) -> String? { nil }
    func createCategory(_ name: String) {}
    func deleteCategory(_ name: String) {}
    func allCategoryNames() -> [String] { [] }
    func queueMove(_ id: Torrent.ID, _ move: QueueMove) {}
    func setFilePriority(torrentID: Torrent.ID, fileID: TorrentFile.ID, priority: FilePriority) {}
    func renameFile(torrentID: Torrent.ID, fileID: TorrentFile.ID, newName: String) {}
}
