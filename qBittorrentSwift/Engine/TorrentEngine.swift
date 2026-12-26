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
    var connection: Connection = .offline
    /// Since the app was first used, this session included.
    var allTimeDownload: Int64 = 0
    var allTimeUpload: Int64 = 0
    /// libtorrent's own statistics, by its names.
    var counters: [String: Int64] = [:]
    /// The limits in use on a remote server, in bytes a second; 0 = none.
    var downloadLimit: Int64 = 0
    var uploadLimit: Int64 = 0

    /// What qBittorrent's status-bar globe says.
    enum Connection { case online, firewalled, offline }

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
    var firstLastPiece = false
    var topOfQueue = false
    /// Where it stays until it is complete. nil = what Settings says, "" = straight in savePath.
    var incompletePath: String? = nil
    /// The category decides the folder, now and when it changes.
    var isAutoManaged = false
    var stopCondition: StopCondition = .none
    var name = ""
    var downloadLimit = 0            // bytes/sec, 0 = unlimited
    var uploadLimit = 0
    var ratioLimit: Double? = nil    // nil = global, < 0 = none
    var seedTimeLimit: Int? = nil
    var inactiveSeedTimeLimit: Int? = nil

    /// What Preferences says to use when no dialog is shown.
    static var defaults: AddOptions {
        AddOptions(startStopped: TorrentSettings.addStopped,
                   preallocate: TorrentSettings.preallocate,
                   category: TorrentSettings.defaultCategory,
                   contentLayout: TorrentContentLayout(rawValue: TorrentSettings.defaultContentLayout) ?? .original,
                   topOfQueue: TorrentSettings.addToTop,
                   isAutoManaged: TorrentSettings.autoManaged,
                   stopCondition: StopCondition(rawValue: TorrentSettings.stopCondition) ?? .none)
    }
}

/// When a new torrent stops by itself, to look it over before it downloads.
enum StopCondition: Int, CaseIterable, Identifiable, Codable {
    case none, metadataReceived, filesChecked
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .none: "None"
        case .metadataReceived: "Metadata received"
        case .filesChecked: "Files checked"
        }
    }
}

/// What happens to the downloaded files when a torrent is removed.
enum RemovedFiles { case keep, trash, erase }

/// Something that happened in the session. All of them are written in the log.
struct EngineEvent {
    enum Kind { case log, added, addFailed, metadata, checked, finished, moved, moveFailed, error, filesLeft, peerBlocked, externalAddress }
    var kind: Kind
    var level: LogEntry.Level
    var hash: String?
    var message: String
    var date: Date
}

struct TrackerEdit: Equatable {
    var url: String
    var tier: Int
}

/// One file in a parsed torrent, shown in the Add dialog's file picker.
struct AddFile: Identifiable {
    let id = UUID()
    var path: String
    var size: Int64
    /// Filler between the files of a v2 torrent. Kept, because files are chosen by position.
    var isPadding = false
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
        return stored.isEmpty ? (NSHomeDirectory() as NSString).appendingPathComponent("Downloads") : stored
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

    static var altSpeedSchedule: AltSpeedSchedule? {
        guard bool("altScheduleEnabled", false) else { return nil }
        return AltSpeedSchedule(startMinute: int("altScheduleStart", 8 * 60),
                                endMinute: int("altScheduleEnd", 20 * 60),
                                days: AltSpeedSchedule.Days(rawValue: int("altScheduleDays", 0)) ?? .everyDay)
    }

    // Behavior
    static var confirmOnDelete: Bool { bool("confirmOnDelete", true) }
    static var trashFilesAtFirst: Bool { bool("trashFilesAtFirst", false) }
    static var showDockSpeeds: Bool { bool("showDockSpeeds", true) }
    static var notifyOnCompletion: Bool { bool("notifyOnCompletion", true) }
    static var preventSleepDownloading: Bool { bool("preventSleepDownloading", false) }
    static var preventSleepSeeding: Bool { bool("preventSleepSeeding", false) }

    // Connection
    static var listenPort: Int { int("listenPort", 6881) }
    static var portForwarding: Bool { bool("portForwarding", true) }
    static var maxConnections: Int { int("maxConnections", 200) }
    static var maxUploads: Int { int("maxUploads", 4) }

    // BitTorrent
    static var enableDHT: Bool { bool("enableDHT", true) }
    static var enableLSD: Bool { bool("enableLSD", true) }
    static var enablePeX: Bool { bool("enablePeX", true) }   // read once, when the session starts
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
    static var showAddDialog: Bool { bool("showAddDialog", true) }
    // 0 starts or stops, 1 shows it in Finder, 2 does nothing.
    static var dblDownloading: Int { int("dblDownloading", 0) }
    static var dblCompleted: Int { int("dblCompleted", 1) }
    static var addStopped: Bool { bool("addStopped", false) }
    static var preallocate: Bool { bool("preallocate", false) }
    static var defaultContentLayout: Int { int("defaultContentLayout", 0) }   // 0 Original, 1 Subfolder, 2 NoSubfolder
    static var defaultCategory: String { defaults.string(forKey: "defaultCategory") ?? "" }
    static var lastSavePath: String { defaults.string(forKey: "lastSavePath") ?? "" }
    static var addToTop: Bool { bool("addToTop", false) }
    static var stopCondition: Int { int("stopCondition", 0) }
    static var deleteTorrentAfterAdding: Bool { bool("deleteTorrentAfterAdding", false) }
    static var appendIncompleteSuffix: Bool { bool("appendIncompleteSuffix", false) }
    /// nil when incomplete torrents aren't kept apart.
    static var incompletePath: String? { enabled("incompleteEnabled", text("incompletePath")) }
    static var excludedFileNames: [String] { bool("excludedNamesEnabled", false) ? lines("excludedNames") : [] }
    static var copyTorrentPath: String? { enabled("copyTorrentEnabled", text("copyTorrentPath")) }
    static var copyFinishedPath: String? { enabled("copyFinishedEnabled", text("copyFinishedPath")) }
    static var recheckOnCompletion: Bool { bool("recheckOnCompletion", false) }

    // Automatic management
    static var autoManaged: Bool { bool("autoManaged", false) }
    static var relocateOnCategoryChange: Bool { bool("relocateOnCategoryChange", true) }
    static var relocateOnPathChange: Bool { bool("relocateOnPathChange", false) }
    static var useSubcategories: Bool { bool("useSubcategories", false) }

    // Automation
    static var runOnAdded: String? { enabled("runOnAddedEnabled", text("runOnAdded")) }
    static var runOnFinished: String? { enabled("runOnFinishedEnabled", text("runOnFinished")) }

    // Connection
    static var peerProtocol: Int { int("peerProtocol", 0) }   // 0 TCP and µTP, 1 TCP, 2 µTP
    static var randomPort: Bool { bool("randomPort", false) }
    static var networkInterface: String { text("networkInterface") }
    static var networkAddress: String { text("networkAddress") }
    static var maxConnectionsPerTorrent: Int { int("maxConnectionsPerTorrent", 100) }
    static var maxUploadsPerTorrent: Int { int("maxUploadsPerTorrent", 4) }
    static var ipFilterPath: String? { enabled("ipFilterEnabled", text("ipFilterPath")) }
    static var ipFilterTrackers: Bool { bool("ipFilterTrackers", false) }
    static var bannedPeers: [String] { lines("bannedPeers") }

    // Seeding limits, continued
    static var maxInactiveMinutesEnabled: Bool { bool("maxInactiveMinutesEnabled", false) }
    static var maxInactiveMinutes: Int { int("maxInactiveMinutes", 1440) }
    static var shareLimitAction: ShareLimitAction { ShareLimitAction(rawValue: int("shareLimitAction", 0)) ?? .stop }

    // Queueing, continued
    static var ignoreSlowTorrents: Bool { bool("ignoreSlowTorrents", false) }
    static var slowDownloadKiB: Int { int("slowDownloadKiB", 2) }
    static var slowUploadKiB: Int { int("slowUploadKiB", 2) }
    static var slowSeconds: Int { int("slowSeconds", 60) }

    // Trackers added to every new download
    static var extraTrackers: [String] {
        (bool("extraTrackersEnabled", false) ? lines("extraTrackers") : [])
            + (bool("extraTrackersURLEnabled", false) ? lines("extraTrackersFetched") : [])
    }

    static func text(_ key: String) -> String { defaults.string(forKey: key) ?? "" }
    static func number(_ key: String, _ fallback: Int) -> Int { int(key, fallback) }
    static func flag(_ key: String, _ fallback: Bool) -> Bool { bool(key, fallback) }
    /// A setting that holds one thing per line.
    static func lines(_ key: String) -> [String] {
        text(key).split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    private static func enabled(_ key: String, _ value: String) -> String? { bool(key, false) && !value.isEmpty ? value : nil }
}

/// The boundary between the UI and whatever actually moves bytes. Core requirements have
/// no defaults; management actions default to no-ops so `MockTorrentEngine` need not
/// implement them. Implementations must invoke `onChange` on the main thread.
protocol TorrentEngine: AnyObject {
    var torrents: [Torrent] { get }
    var speedHistory: [SpeedSample] { get }
    var stats: SessionStats { get }
    var onChange: (() -> Void)? { get set }
    var onEvents: (([EngineEvent]) -> Void)? { get set }

    func start()

    func addMagnet(_ uri: String)
    func pause(_ id: Torrent.ID)
    func resume(_ id: Torrent.ID)
    func remove(_ id: Torrent.ID, files: RemovedFiles)

    func toggleFileSelection(torrentID: Torrent.ID, fileID: TorrentFile.ID)
    func setAllFiles(torrentID: Torrent.ID, selected: Bool)
    func setFilePriority(torrentID: Torrent.ID, fileID: TorrentFile.ID, priority: FilePriority)
    func setFilePriority(torrentID: Torrent.ID, fileIDs: [TorrentFile.ID], priority: FilePriority)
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
    func removeTrackers(_ id: Torrent.ID, urls: [String])

    /// The torrent whose expensive details (peer list) should be fetched each poll — the one
    /// shown in the detail panel. nil means fetch nothing extra.
    func setDetailFocus(_ id: Torrent.ID?)
    /// Makes sure that a torrent's trackers and files are known, on screen or not.
    func loadDetails(_ id: Torrent.ID, completion: @escaping () -> Void)
    /// Each is ip:port. Only for engines that keep the list of banned peers themselves.
    func banPeers(_ addresses: [String])

    // Per-torrent seeding limit overrides. nil = follow global; < 0 = no limit.
    func setRatioLimit(_ id: Torrent.ID, ratio: Double?)
    func setSeedTimeLimit(_ id: Torrent.ID, minutes: Int?)

    func setFirstLastPiece(_ id: Torrent.ID, enabled: Bool)
    /// Saves the .torrent file and says whether that worked, now or a moment later.
    func exportTorrent(_ id: Torrent.ID, to path: String, completion: @escaping (Bool) -> Void)
    func setCategoryPath(_ name: String, path: String)
    func categoryPath(_ name: String) -> String?
    func setAutoManaged(_ id: Torrent.ID, enabled: Bool)

    func setInactiveSeedTimeLimit(_ id: Torrent.ID, minutes: Int?)
    func setLimitAction(_ id: Torrent.ID, _ action: ShareLimitAction?)
    func setSuperSeeding(_ id: Torrent.ID, enabled: Bool)
    func setDiscovery(_ id: Torrent.ID, dht: Bool, pex: Bool, lsd: Bool)
    func setComment(_ id: Torrent.ID, _ comment: String)

    func setTrackers(_ id: Torrent.ID, _ trackers: [TrackerEdit])
    func reannounce(_ id: Torrent.ID, trackers: [String])
    func addWebSeeds(_ id: Torrent.ID, urls: [String])
    func removeWebSeeds(_ id: Torrent.ID, urls: [String])
    func addPeers(_ id: Torrent.ID, addresses: [String]) -> Int

    func torrentData(_ id: Torrent.ID) -> Data?
    /// Every file, in the torrent's own order, whichever torrent is on screen.
    func files(_ id: Torrent.ID) -> [EngineFile]
    /// The web seeds, and one byte per piece (0 = missing, 1 = have, 2 = downloading), for any
    /// torrent and not only the one on screen.
    func webSeedsAndPieces(_ id: Torrent.ID) -> (webSeeds: [String], pieces: Data)
    func setFilePriorities(_ id: Torrent.ID, indices: [Int], priority: FilePriority)
    func renameFile(_ id: Torrent.ID, index: Int, path: String)

    /// Starts looking for a magnet's file list. metadataFile returns it as a .torrent file.
    func startMetadataFetch(_ magnet: String)
    func metadataFile(for infoHash: String) -> String?
    func cancelMetadataFetch(_ infoHash: String)

    /// Reads the list of blocked addresses again. The number of ranges in it, nil = unreadable.
    func reloadIPFilter(completion: @escaping (Int?) -> Void)

    func createTag(_ name: String)
    func deleteTag(_ name: String)
    func allTagNames() -> [String]
    func setSessionPaused(_ paused: Bool)

    // Category registry (categories can exist with no torrents, like qBittorrent).
    func createCategory(_ name: String)
    func deleteCategory(_ name: String)
    func allCategoryNames() -> [String]

    func queueMove(_ id: Torrent.ID, _ move: QueueMove)

    /// Takes over torrents from the original qBittorrent.
    func importTorrents(_ torrents: [QBittorrentLibrary.Entry], categories: [String: String], tags: [String], startRunning: Bool)
}

/// One file as the engine numbers them.
struct EngineFile {
    var index: Int
    var path: String
    var size: Int64
    var progress: Double
    var priority: FilePriority
}

extension TorrentEngine {
    func setAutoManaged(_ id: Torrent.ID, enabled: Bool) {}
    func setInactiveSeedTimeLimit(_ id: Torrent.ID, minutes: Int?) {}
    func setLimitAction(_ id: Torrent.ID, _ action: ShareLimitAction?) {}
    func setSuperSeeding(_ id: Torrent.ID, enabled: Bool) {}
    func setDiscovery(_ id: Torrent.ID, dht: Bool, pex: Bool, lsd: Bool) {}
    func setComment(_ id: Torrent.ID, _ comment: String) {}
    func setTrackers(_ id: Torrent.ID, _ trackers: [TrackerEdit]) {}
    func reannounce(_ id: Torrent.ID, trackers: [String]) {}
    func addWebSeeds(_ id: Torrent.ID, urls: [String]) {}
    func removeWebSeeds(_ id: Torrent.ID, urls: [String]) {}
    func addPeers(_ id: Torrent.ID, addresses: [String]) -> Int { 0 }
    func torrentData(_ id: Torrent.ID) -> Data? { nil }
    func files(_ id: Torrent.ID) -> [EngineFile] { [] }
    func webSeedsAndPieces(_ id: Torrent.ID) -> (webSeeds: [String], pieces: Data) { ([], Data()) }
    func setFilePriorities(_ id: Torrent.ID, indices: [Int], priority: FilePriority) {}
    func renameFile(_ id: Torrent.ID, index: Int, path: String) {}
    func startMetadataFetch(_ magnet: String) {}
    func metadataFile(for infoHash: String) -> String? { nil }
    func cancelMetadataFetch(_ infoHash: String) {}
    func reloadIPFilter(completion: @escaping (Int?) -> Void) { completion(0) }
    func createTag(_ name: String) {}
    func setSessionPaused(_ paused: Bool) {}
    func deleteTag(_ name: String) {}
    func allTagNames() -> [String] { [] }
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
    func removeTrackers(_ id: Torrent.ID, urls: [String]) {}
    func setDetailFocus(_ id: Torrent.ID?) {}
    func setRatioLimit(_ id: Torrent.ID, ratio: Double?) {}
    func setSeedTimeLimit(_ id: Torrent.ID, minutes: Int?) {}
    func setFirstLastPiece(_ id: Torrent.ID, enabled: Bool) {}
    func exportTorrent(_ id: Torrent.ID, to path: String, completion: @escaping (Bool) -> Void) { completion(false) }
    func loadDetails(_ id: Torrent.ID, completion: @escaping () -> Void) { completion() }
    func banPeers(_ addresses: [String]) {}
    func setCategoryPath(_ name: String, path: String) {}
    func categoryPath(_ name: String) -> String? { nil }
    func createCategory(_ name: String) {}
    func deleteCategory(_ name: String) {}
    func allCategoryNames() -> [String] { [] }
    func queueMove(_ id: Torrent.ID, _ move: QueueMove) {}
    func importTorrents(_ torrents: [QBittorrentLibrary.Entry], categories: [String: String], tags: [String], startRunning: Bool) {}
    func setFilePriority(torrentID: Torrent.ID, fileID: TorrentFile.ID, priority: FilePriority) {}
    func setFilePriority(torrentID: Torrent.ID, fileIDs: [TorrentFile.ID], priority: FilePriority) {
        fileIDs.forEach { setFilePriority(torrentID: torrentID, fileID: $0, priority: priority) }
    }
    func renameFile(torrentID: Torrent.ID, fileID: TorrentFile.ID, newName: String) {}
}

extension TorrentEngine {
    /// The folder for a category: its own, or one named after it when subcategories or the
    /// default folder are used. A subcategory without a folder goes inside its parent's.
    func folder(forCategory name: String) -> String {
        let base = TorrentSettings.downloadPath
        guard !name.isEmpty else { return base }
        if let own = categoryPath(name), !own.isEmpty {
            return own.hasPrefix("/") ? own : (base as NSString).appendingPathComponent(own)
        }
        if TorrentSettings.useSubcategories, let slash = name.lastIndex(of: "/") {
            return (folder(forCategory: String(name[..<slash])) as NSString).appendingPathComponent(String(name[name.index(after: slash)...]))
        }
        return (base as NSString).appendingPathComponent(name)
    }
}
