import AppKit
import Foundation

/// Drives a real libtorrent session through `LTEngineBridge`, polling once a second and
/// mapping the snapshot onto the app's models with stable identities. Categories, tags and
/// custom names — which libtorrent has no concept of — are kept here and persisted.
///
/// The poll itself (a batch of blocking libtorrent calls per torrent) runs on `pollQueue`;
/// everything else — all state below, and every action — stays on the main thread.
final class LibTorrentEngine: TorrentEngine {
    private(set) var torrents: [Torrent] = []
    private(set) var speedHistory: [SpeedSample] = []
    private(set) var stats: SessionStats = .zero

    var onChange: (() -> Void)?
    var onEvents: (([EngineEvent]) -> Void)?

    let bridge: LTEngineBridge
    private let pexEnabled = TorrentSettings.enablePeX

    /// Added with "top of the queue"; moved there once the session lists them.
    private var pendingTopOfQueue: Set<String> = []
    /// First/last-piece priority needs the file list, which a magnet only gets later. Hashes
    /// it has been applied to in this run.
    private var firstLastApplied: Set<String> = []
    /// "Recheck when complete" checks each download once.
    var recheckedAfterCompletion: Set<String> = []
    /// Moves out of the folder for incomplete torrents, asked for since launch.
    var finishMoves: [String: FinishMove] = [:]
    /// Torrents that still have something to do after their download, by hash.
    var isFinishing: ((String) -> Bool)?
    /// Finished in this run. libtorrent also says so at launch and after every recheck.
    var finished: Set<String> = []
    private var timer: Timer?
    private var ticks = 0
    private var terminationObserver: NSObjectProtocol?

    private let pollQueue = DispatchQueue(label: "qBittorrentSwift.poll", qos: .userInitiated)
    private var pollInFlight = false
    private var isPollWanted = false
    private var pollSequence = 0
    /// Hash → the newest poll started before its removal. A snapshot from that poll or an
    /// earlier one may still list the torrent, and must not resurrect it in the UI.
    private var removedAtPoll: [String: Int] = [:]

    // Stable identity across polls.
    private(set) var byHash: [String: Torrent] = [:]
    private var order: [String] = []
    private var trees: [String: FileTree] = [:]
    private var detailFocus: Torrent.ID?

    private var downloadSamples: [Int64] = []
    private var uploadSamples: [Int64] = []

    /// Totals of the sessions before this one.
    private var pastTotals = UserTotals()
    private var sessionTotals = UserTotals()
    struct UserTotals: Codable { var download: Int64 = 0, upload: Int64 = 0 }
    private let totalsURL: URL
    /// What the last applied list of blocked addresses was read from.
    private var appliedIPFilter: [String]?
    private var appliedTorrentLimits: [Int]?
    private var appliedPaths: [String] = []
    private let filterQueue = DispatchQueue(label: "qBittorrentSwift.ipfilter", qos: .utility)

    // App-level organization layer.
    struct Organization: Codable {
        var categories: [String: String] = [:]
        var tags: [String: [String]] = [:]
        var names: [String: String] = [:]
        var ratioLimits: [String: Double] = [:]   // per hash; <0 = unlimited, absent = use global
        var seedTimeLimits: [String: Int] = [:]    // minutes; <0 = unlimited, absent = use global
        var firstLastPiece: Set<String> = []       // hashes with first/last-piece priority on
        var categoryPaths: [String: String] = [:]  // category name → default save path
        var knownCategories: Set<String> = []       // categories that persist even with no torrents

        var finishPaths: [String: String] = [:]     // hash → folder to move to once complete
        var inactiveLimits: [String: Int] = [:]     // minutes; <0 = unlimited, absent = use global
        var limitActions: [String: ShareLimitAction] = [:]
        var autoManaged: Set<String> = []           // hashes whose category decides the folder
        var comments: [String: String] = [:]        // edited here; the torrent's own can't change
        var knownTags: Set<String> = []

        init() {}

        // Decode every field as optional so adding a field never fails to load older
        // organization.json files (synthesized Codable would otherwise require each key).
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            categories = try c.decodeIfPresent([String: String].self, forKey: .categories) ?? [:]
            tags = try c.decodeIfPresent([String: [String]].self, forKey: .tags) ?? [:]
            names = try c.decodeIfPresent([String: String].self, forKey: .names) ?? [:]
            ratioLimits = try c.decodeIfPresent([String: Double].self, forKey: .ratioLimits) ?? [:]
            seedTimeLimits = try c.decodeIfPresent([String: Int].self, forKey: .seedTimeLimits) ?? [:]
            firstLastPiece = try c.decodeIfPresent(Set<String>.self, forKey: .firstLastPiece) ?? []
            categoryPaths = try c.decodeIfPresent([String: String].self, forKey: .categoryPaths) ?? [:]
            knownCategories = try c.decodeIfPresent(Set<String>.self, forKey: .knownCategories) ?? []
            finishPaths = try c.decodeIfPresent([String: String].self, forKey: .finishPaths) ?? [:]
            inactiveLimits = try c.decodeIfPresent([String: Int].self, forKey: .inactiveLimits) ?? [:]
            limitActions = try c.decodeIfPresent([String: ShareLimitAction].self, forKey: .limitActions) ?? [:]
            autoManaged = try c.decodeIfPresent(Set<String>.self, forKey: .autoManaged) ?? []
            comments = try c.decodeIfPresent([String: String].self, forKey: .comments) ?? [:]
            knownTags = try c.decodeIfPresent(Set<String>.self, forKey: .knownTags) ?? []
        }

        /// Forgets everything about one torrent.
        mutating func forget(_ hash: String) {
            categories[hash] = nil
            tags[hash] = nil
            names[hash] = nil
            ratioLimits[hash] = nil
            seedTimeLimits[hash] = nil
            firstLastPiece.remove(hash)
            finishPaths[hash] = nil
            inactiveLimits[hash] = nil
            limitActions[hash] = nil
            autoManaged.remove(hash)
            comments[hash] = nil
        }
    }
    var organization = Organization()
    private let organizationURL: URL

    /// Well-seeded, Creative Commons. Prefilled in the Add sheet and auto-added when
    /// QBT_DEMO_MAGNET is set, so the live engine has something to show without manual input.
    static let demoMagnet = "magnet:?xt=urn:btih:dd8255ecdc7ca55fb0bbf81323d87062db1f6d1c&dn=Big+Buck+Bunny&tr=udp%3A%2F%2Ftracker.opentrackr.org%3A1337%2Fannounce&tr=udp%3A%2F%2Fexplodie.org%3A6969&tr=udp%3A%2F%2Fopen.demonii.com%3A1337%2Fannounce&tr=udp%3A%2F%2Ftracker.openbittorrent.com%3A6969%2Fannounce"

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("qBittorrentSwift", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        organizationURL = support.appendingPathComponent("organization.json")

        totalsURL = support.appendingPathComponent("statistics.json")
        if let data = try? Data(contentsOf: totalsURL), let totals = try? JSONDecoder().decode(UserTotals.self, from: data) { pastTotals = totals }

        bridge = LTEngineBridge(defaultSavePath: TorrentSettings.downloadPath, enablePeX: pexEnabled)
        loadOrganization()
        applyConfig()
    }

    deinit {
        timer?.invalidate()
        if let terminationObserver { NotificationCenter.default.removeObserver(terminationObserver) }
        bridge.flushResumeData()
    }

    func start() {
        if ProcessInfo.processInfo.environment["QBT_DEMO_MAGNET"] != nil {
            addMagnet(Self.demoMagnet)
        }
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        // Resume data is saved asynchronously, so a quit has to wait for it explicitly —
        // otherwise everything since the last periodic save (up to 15 s) is lost.
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.timer?.invalidate()
            self?.saveTotals()
            self?.bridge.flushResumeData()
        }
        tick()
    }

    /// Kicks off one poll on the background queue. If the previous one hasn't come back yet
    /// (a huge session, a stalled disk) this tick is skipped rather than queued behind it.
    /// An extra poll, right after a command, is not one of the seconds that are counted.
    private func tick(isExtra: Bool = false) {
        guard !pollInFlight else {
            // The one on its way may have begun before the command.
            if isExtra { pollSoon() }
            return
        }
        pollInFlight = true
        pollSequence += 1
        let sequence = pollSequence
        // Fetch the (potentially large) peer list only for the torrent on screen.
        let focusHash = detailFocus.flatMap { hash(for: $0) }
        // Trackers and limits change rarely and cost a call per torrent.
        let withTrackers = isExtra || sequence < 3 || sequence % 5 == 0 || byHash.count < 50

        pollQueue.async { [weak self, bridge] in
            let snapshot = bridge.refreshWithFiles(for: focusHash.map { [$0] } ?? [], trackers: withTrackers)
            let peers = focusHash.map { bridge.peers(for: $0) }
            let detail = focusHash.map { bridge.detail(for: $0) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.pollInFlight = false
                self.apply(snapshot, sequence: sequence, isExtra: isExtra, peers: peers, detail: detail, focusHash: focusHash)
            }
        }
    }

    /// Shows what a command did without waiting for the next poll. Many commands at once make one poll.
    func pollSoon() {
        guard !isPollWanted else { return }
        isPollWanted = true
        // libtorrent carries out a command on its own thread, a moment later.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            self?.isPollWanted = false
            self?.tick(isExtra: true)
        }
    }

    func readAlerts() { pollQueue.async { [bridge] in bridge.readAlerts() } }

    /// Something for libtorrent to do with one torrent.
    func command(_ id: Torrent.ID, _ body: (String) -> Void) {
        guard let hash = hash(for: id) else { return }
        body(hash)
        pollSoon()
    }

    private func apply(_ snapshot: LTSessionSnapshot, sequence: Int, isExtra: Bool, peers: [LTPeerInfo]?, detail: LTTorrentDetail?, focusHash: String?) {
        stats = SessionStats(dhtNodes: snapshot.dhtNodes,
                             downloadSpeed: snapshot.downloadRate,
                             downloadSession: snapshot.totalDownload,
                             uploadSpeed: snapshot.uploadRate,
                             uploadSession: snapshot.totalUpload,
                             connection: snapshot.hasIncomingConnections ? .online
                                 : snapshot.listening ? .firewalled : .offline,
                             allTimeDownload: pastTotals.download + snapshot.totalDownload,
                             allTimeUpload: pastTotals.upload + snapshot.totalUpload,
                             counters: snapshot.counters.mapValues(\.int64Value))
        sessionTotals = UserTotals(download: snapshot.totalDownload, upload: snapshot.totalUpload)

        var present = Set<String>()
        var newOrder: [String] = []
        // Removals this snapshot can no longer contradict are forgotten.
        removedAtPoll = removedAtPoll.filter { $0.value >= sequence }
        for info in snapshot.torrents {
            let hash = info.infoHash
            if removedAtPoll[hash] != nil { continue }   // removed after this poll started
            present.insert(hash)
            newOrder.append(hash)
            var torrent = byHash[hash] ?? Torrent(name: "", size: 0, progress: 0, state: .downloading,
                                                  seedsConnected: 0, seedsTotal: 0, peersConnected: 0, peersTotal: 0,
                                                  downloadSpeed: 0, uploadSpeed: 0, eta: nil, ratio: 0,
                                                  category: "", tags: [], addedOn: Date(), completedOn: nil,
                                                  savePath: "", files: [], trackers: [], peers: [],
                                                  downloaded: 0, uploaded: 0)
            apply(info, to: &torrent)
            byHash[hash] = torrent
            if torrent.state == .downloading { finished.remove(hash) }
            moveIfComplete(torrent)
            if pendingTopOfQueue.remove(hash) != nil { bridge.queueTop(hash) }
            if info.hasMetadata, organization.firstLastPiece.contains(hash),
               firstLastApplied.insert(hash).inserted {
                bridge.setFirstLastPiecePriority(hash, enabled: true)
            }
        }
        let departed = order.filter { !present.contains($0) }
        for hash in departed {
            byHash[hash] = nil
            trees[hash] = nil
        }
        order = newOrder

        if let hash = focusHash, let peers, var torrent = byHash[hash] {
            Self.apply(peers, detail, to: &torrent)
            byHash[hash] = torrent
        }

        torrents = order.compactMap { byHash[$0] }

        if !isExtra {
            recordSpeedSample(download: snapshot.downloadRate, upload: snapshot.uploadRate)

            ticks += 1
            if ticks % 15 == 0 {
                bridge.saveAllResumeData()
                saveTotals()
            }
        }

        onChange?()
        if !snapshot.events.isEmpty { handle(snapshot.events) }
        let count = torrents.count
        enforceSeedingLimits()
        if torrents.count != count { onChange?() }
    }

    private static func apply(_ peers: [LTPeerInfo], _ detail: LTTorrentDetail?, to torrent: inout Torrent) {
        torrent.peers = peers.map {
            Peer(ip: $0.ip, port: Int($0.port), countryFlag: "", connection: $0.connection,
                 flags: $0.flags, client: $0.client, progress: $0.progress,
                 downSpeed: $0.downSpeed, upSpeed: $0.upSpeed,
                 downloaded: $0.downloaded, uploaded: $0.uploaded)
        }
        if let detail {
            torrent.webSeeds = detail.webSeeds
            torrent.pieceMap = PieceMap(states: detail.pieceStates, peers: detail.pieceAvailability)
        }
    }

    private func apply(_ info: LTTorrentInfo, to torrent: inout Torrent) {
        let base = info.name.isEmpty ? "Retrieving metadata…" : info.name
        torrent.name = organization.names[info.infoHash] ?? base
        torrent.size = info.size
        torrent.progress = info.progress
        torrent.state = Self.mapState(info.stateCode)
        torrent.downloadSpeed = info.downloadRate
        torrent.uploadSpeed = info.uploadRate
        torrent.seedsConnected = Int(info.numSeeds)
        torrent.seedsTotal = Int(info.numSeedsTotal)
        torrent.peersConnected = Int(info.numPeers)
        torrent.peersTotal = Int(info.numPeersTotal)
        torrent.downloaded = info.downloaded
        torrent.uploaded = info.uploaded
        torrent.ratio = info.ratio
        torrent.eta = info.etaSeconds >= 0 ? Int(info.etaSeconds) : nil
        torrent.queuePosition = Int(info.queuePosition)
        torrent.sequential = info.sequential
        torrent.availability = info.availability
        torrent.savePath = info.savePath
        torrent.finishPath = organization.finishPaths[info.infoHash]
        torrent.couldNotMove = (finishMoves[info.infoHash]?.failures ?? 0) > 0
        torrent.hash = info.infoHash
        torrent.contentName = info.contentName
        torrent.fileCount = Int(info.fileCount)
        torrent.hasMetadata = info.hasMetadata
        torrent.isPrivate = info.isPrivate
        torrent.isForced = info.forced
        torrent.superSeeding = info.superSeeding
        torrent.isAutoManaged = organization.autoManaged.contains(info.infoHash)
        torrent.usesDHT = !info.dhtDisabled
        torrent.usesPeX = !info.pexDisabled
        torrent.usesLSD = !info.lsdDisabled
        torrent.sizeWanted = info.sizeWanted
        torrent.sessionDownloaded = info.sessionDownloaded
        torrent.sessionUploaded = info.sessionUploaded
        torrent.activeTime = Int(info.activeTime)
        torrent.idleSeconds = info.idleSeconds < 0 ? nil : Int(info.idleSeconds)
        torrent.lastSeenComplete = info.lastSeenComplete > 0 ? Date(timeIntervalSince1970: TimeInterval(info.lastSeenComplete)) : nil
        torrent.nextAnnounce = max(0, Int(info.nextAnnounce))
        torrent.currentTracker = info.currentTracker
        torrent.errorText = info.errorText
        torrent.inactiveSeedTimeLimit = organization.inactiveLimits[info.infoHash]
        torrent.limitAction = organization.limitActions[info.infoHash]
        torrent.infoHashV1 = info.infoHashV1
        torrent.infoHashV2 = info.infoHashV2
        torrent.comment = organization.comments[info.infoHash] ?? info.comment
        torrent.createdBy = info.createdBy
        torrent.creationDate = info.creationDate > 0 ? Date(timeIntervalSince1970: TimeInterval(info.creationDate)) : nil
        torrent.pieceCount = Int(info.numPieces)
        torrent.pieceLength = info.pieceLength
        torrent.piecesHave = Int(info.piecesHave)
        torrent.wasted = info.wasted
        torrent.connectionsCurrent = Int(info.connectionsCurrent)
        torrent.connectionsLimit = Int(info.connectionsLimit)
        if info.addedTime > 0 { torrent.addedOn = Date(timeIntervalSince1970: TimeInterval(info.addedTime)) }
        torrent.completedOn = info.completedTime > 0 ? Date(timeIntervalSince1970: TimeInterval(info.completedTime)) : nil
        // Counted back from now, so it would wobble by a second at every poll.
        if let idle = torrent.idleSeconds {
            let when = Date(timeIntervalSinceNow: -TimeInterval(idle))
            if abs(when.timeIntervalSince(torrent.lastActivity ?? .distantPast)) > 2 { torrent.lastActivity = when }
        } else if torrent.lastActivity == nil {
            torrent.lastActivity = torrent.completedOn ?? torrent.addedOn
        }
        torrent.category = organization.categories[info.infoHash] ?? ""
        torrent.tags = organization.tags[info.infoHash] ?? []
        torrent.seedingTime = Int(info.seedingTime)
        torrent.ratioLimit = organization.ratioLimits[info.infoHash]
        torrent.seedTimeLimit = organization.seedTimeLimits[info.infoHash]
        torrent.firstLastPiece = organization.firstLastPiece.contains(info.infoHash)
        if let files = info.files { torrent.files = makeFiles(files, hash: info.infoHash) }
        guard let trackers = info.trackers else { return }
        torrent.downloadLimit = info.downloadLimit
        torrent.uploadLimit = info.uploadLimit
        torrent.trackers = peerSources(of: torrent) + trackers.map {
            TrackerInfo(tier: String($0.tier), url: $0.url,
                        status: Self.mapTrackerStatus($0.statusCode),
                        seeds: $0.seeds < 0 ? nil : Int($0.seeds),
                        leeches: $0.leeches < 0 ? nil : Int($0.leeches),
                        downloaded: $0.timesDownloaded < 0 ? nil : Int($0.timesDownloaded),
                        message: $0.message)
        }
    }

    /// The rows qBittorrent lists above the real trackers.
    private func peerSources(of torrent: Torrent) -> [TrackerInfo] {
        // A private torrent finds its peers through its trackers only.
        [("DHT", TorrentSettings.enableDHT && torrent.usesDHT && !torrent.isPrivate),
         ("PeX", pexEnabled && torrent.usesPeX && !torrent.isPrivate),
         ("LSD", TorrentSettings.enableLSD && torrent.usesLSD && !torrent.isPrivate)].map { name, on in
            TrackerInfo(tier: "", url: "** [\(name)] **", status: on ? .working : .disabled,
                        seeds: nil, leeches: nil, downloaded: nil, message: "")
        }
    }

    private static func mapTrackerStatus(_ code: Int32) -> TrackerInfo.Status {
        switch code {
        case 1: .working
        case 2: .updating
        case 3: .notWorking
        default: .notContacted
        }
    }

    private func makeFiles(_ files: [LTFileInfo], hash: String) -> [TorrentFile] {
        trees[hash, default: FileTree()].update(files.enumerated().filter { !$0.element.isPadding }.map { index, file in
            FileTree.Entry(index: index, path: file.path, size: file.size, progress: file.progress,
                           priority: Self.mapPriority(file.priority), availability: file.availability)
        })
        return trees[hash]?.roots ?? []
    }

    // MARK: - Actions

    func addMagnet(_ uri: String) { addTorrent(uri, isFile: false, options: AddOptions()) }

    func addTorrent(_ source: String, isFile: Bool, options: AddOptions) {
        let info = bridge.parseSource(source, isFile: isFile)
        guard info.valid else { return }
        bridge.finishRemovals()   // the old files of the same torrent may still be on their way to the Trash
        let hash = info.infoHash
        let defaultPath = TorrentSettings.downloadPath

        // A category's own folder is used in Automatic mode, and when the path was left alone.
        var savePath = options.savePath ?? defaultPath
        if options.isAutoManaged || (!options.category.isEmpty && savePath == defaultPath) {
            savePath = folder(forCategory: options.category)
        }
        let incomplete = options.incompletePath ?? TorrentSettings.incompletePath ?? ""

        let opts = LTAddOptions()
        opts.savePath = savePath
        if !incomplete.isEmpty, incomplete != savePath, !options.skipHashCheck,
           !contentExists(info.files.filter { !$0.isPadding }.map(\.path), in: savePath) {
            opts.savePath = incomplete
            organization.finishPaths[hash] = savePath
        }
        opts.startStopped = options.startStopped || (options.stopCondition == .metadataReceived && info.hasMetadata)
        opts.stopCondition = Int32(options.stopCondition.rawValue)
        opts.sequential = options.sequential
        opts.skipHashCheck = options.skipHashCheck
        opts.preallocate = options.preallocate
        opts.contentLayout = Int32(options.contentLayout.rawValue)
        opts.maxConnections = Int32(clamping: TorrentSettings.maxConnectionsPerTorrent)
        opts.maxUploads = Int32(clamping: TorrentSettings.maxUploadsPerTorrent)
        opts.downloadLimit = Int32(clamping: options.downloadLimit)
        opts.uploadLimit = Int32(clamping: options.uploadLimit)
        opts.extraTrackers = info.isPrivate ? [] : TorrentSettings.extraTrackers.filter { !info.trackers.contains($0) }

        // Files whose names are on the excluded list aren't downloaded, unless chosen by hand.
        var priorities = options.filePriorities
        let excluded = FileNamePatterns(TorrentSettings.excludedFileNames)
        if priorities.isEmpty, !excluded.isEmpty, !info.files.isEmpty {
            priorities = info.files.map { excluded.matches($0.path) ? 0 : 4 }
        }
        if !priorities.isEmpty { opts.filePriorities = priorities.map { NSNumber(value: $0) } }

        // Kept by info hash, so they are there as soon as the torrent is.
        if !options.category.isEmpty {
            organization.categories[hash] = options.category
            organization.knownCategories.insert(options.category)
        }
        if !options.tags.isEmpty {
            organization.tags[hash] = options.tags
            organization.knownTags.formUnion(options.tags)
        }
        if !options.name.isEmpty { organization.names[hash] = options.name }
        if options.firstLastPiece { organization.firstLastPiece.insert(hash) }
        if options.topOfQueue { pendingTopOfQueue.insert(hash) }
        if options.isAutoManaged { organization.autoManaged.insert(hash) }
        organization.ratioLimits[hash] = options.ratioLimit
        organization.seedTimeLimits[hash] = options.seedTimeLimit
        organization.inactiveLimits[hash] = options.inactiveSeedTimeLimit
        saveOrganization()

        if isFile { bridge.addTorrentFile(source, options: opts) }
        else { bridge.addMagnet(source, options: opts) }
        pollSoon()
    }

    /// Data that is already in its final place is used there, not downloaded again elsewhere.
    private func contentExists(_ paths: [String], in folder: String) -> Bool {
        paths.contains { FileManager.default.fileExists(atPath: (folder as NSString).appendingPathComponent($0)) }
    }

    func pause(_ id: Torrent.ID) { command(id) { bridge.pause($0) } }
    func resume(_ id: Torrent.ID) { command(id) { bridge.resume($0) } }
    func forceStart(_ id: Torrent.ID) { command(id) { bridge.forceStart($0) } }
    func forceRecheck(_ id: Torrent.ID) { command(id) { bridge.forceRecheck($0) } }
    func forceReannounce(_ id: Torrent.ID) { command(id) { bridge.forceReannounce($0) } }

    func remove(_ id: Torrent.ID, files: RemovedFiles) {
        guard let hash = hash(for: id) else { return }
        let way: LTRemovedFiles = switch files { case .keep: .keep; case .trash: .trash; case .erase: .erase }
        bridge.remove(hash, files: way)
        // Gone at once, so that adding it again right away isn't taken for a duplicate.
        byHash[hash] = nil
        trees[hash] = nil
        order.removeAll { $0 == hash }
        torrents.removeAll { $0.id == id }
        removedAtPoll[hash] = pollSequence
        organization.forget(hash)
        firstLastApplied.remove(hash)
        finishMoves[hash] = nil
        pendingTopOfQueue.remove(hash)
        saveOrganization()
    }

    func setLocation(_ id: Torrent.ID, path: String) {
        guard let hash = hash(for: id) else { return }
        organization.autoManaged.remove(hash)   // a folder chosen by hand stays
        move(hash, to: path)
        changed()
    }
    func setSequential(_ id: Torrent.ID, enabled: Bool) { command(id) { bridge.setSequential($0, enabled: enabled) } }
    func setDownloadLimit(_ id: Torrent.ID, bytesPerSecond: Int) { command(id) { bridge.setDownloadLimit($0, bytesPerSecond: Int32(clamping: bytesPerSecond)) } }
    func setUploadLimit(_ id: Torrent.ID, bytesPerSecond: Int) { command(id) { bridge.setUploadLimit($0, bytesPerSecond: Int32(clamping: bytesPerSecond)) } }

    func toggleFileSelection(torrentID: Torrent.ID, fileID: TorrentFile.ID) {
        guard let node = hash(for: torrentID).flatMap({ trees[$0] })?.file(fileID) else { return }
        // A folder toggles all its files at once.
        setFilePriority(torrentID: torrentID, fileID: fileID, priority: node.isSelected ? .skip : .normal)
    }

    func setAllFiles(torrentID: Torrent.ID, selected: Bool) {
        guard let tree = hash(for: torrentID).flatMap({ trees[$0] }) else { return }
        tree.roots.forEach { setFilePriority(torrentID: torrentID, fileID: $0.id, priority: selected ? .normal : .skip) }
    }

    func setFilePriority(torrentID: Torrent.ID, fileID: TorrentFile.ID, priority: FilePriority) {
        guard let tree = hash(for: torrentID).flatMap({ trees[$0] }) else { return }
        setFilePriorities(torrentID, indices: tree.indices(of: fileID), priority: priority)
    }

    static func priorityValue(_ priority: FilePriority) -> Int {
        switch priority {
        case .skip: 0
        case .normal: 4
        case .high: 6
        case .maximal: 7
        }
    }

    func renameFile(torrentID: Torrent.ID, fileID: TorrentFile.ID, newName: String) {
        guard let hash = hash(for: torrentID), let tree = trees[hash],
              let file = tree.file(fileID), let index = tree.indices(of: fileID).first,
              !newName.isEmpty, !newName.split(separator: "/").contains("..") else { return }
        if file.isDirectory {
            // A folder only exists in the paths of the files in it.
            let old = file.relativePath, parent = (old as NSString).deletingLastPathComponent
            let new = parent.isEmpty ? newName : parent + "/" + newName
            for (index, item) in bridge.files(for: hash).enumerated() where item.path.hasPrefix(old + "/") {
                bridge.renameFile(hash, fileIndex: Int32(index), toPath: new + item.path.dropFirst(old.count))
            }
            pollSoon()
            return
        }
        let parent = (file.relativePath as NSString).deletingLastPathComponent
        let newPath = parent.isEmpty ? newName : parent + "/" + newName
        bridge.renameFile(hash, fileIndex: Int32(index), toPath: newPath)
        pollSoon()
    }

    func setDetailFocus(_ id: Torrent.ID?) { detailFocus = id }

    /// Only this torrent, without a poll of all of them.
    func loadDetails(_ id: Torrent.ID, completion: @escaping () -> Void) {
        guard let hash = hash(for: id) else { return completion() }
        pollQueue.async { [weak self, bridge] in
            let files = bridge.files(for: hash), peers = bridge.peers(for: hash), detail = bridge.detail(for: hash)
            DispatchQueue.main.async {
                if let self, var torrent = self.byHash[hash] {
                    if !files.isEmpty { torrent.files = self.makeFiles(files, hash: hash) }
                    Self.apply(peers, detail, to: &torrent)
                    self.byHash[hash] = torrent
                    self.publish()
                }
                completion()
            }
        }
    }

    func queueMove(_ id: Torrent.ID, _ move: QueueMove) {
        command(id) { hash in
            switch move {
            case .top: bridge.queueTop(hash)
            case .up: bridge.queueUp(hash)
            case .down: bridge.queueDown(hash)
            case .bottom: bridge.queueBottom(hash)
            }
        }
    }

    func setRatioLimit(_ id: Torrent.ID, ratio: Double?) {
        guard let hash = hash(for: id) else { return }
        organization.ratioLimits[hash] = ratio
        byHash[hash]?.ratioLimit = ratio
        changed()
    }

    func setSeedTimeLimit(_ id: Torrent.ID, minutes: Int?) {
        guard let hash = hash(for: id) else { return }
        organization.seedTimeLimits[hash] = minutes
        byHash[hash]?.seedTimeLimit = minutes
        changed()
    }

    func setFirstLastPiece(_ id: Torrent.ID, enabled: Bool) {
        guard let hash = hash(for: id) else { return }
        if enabled { organization.firstLastPiece.insert(hash) } else { organization.firstLastPiece.remove(hash) }
        byHash[hash]?.firstLastPiece = enabled
        bridge.setFirstLastPiecePriority(hash, enabled: enabled)
        changed()
    }

    @discardableResult
    func exportTorrent(_ id: Torrent.ID, to path: String, completion: @escaping (Bool) -> Void) {
        completion(hash(for: id).map { bridge.exportTorrent($0, toPath: path) } ?? false)
    }

    func setCategoryPath(_ name: String, path: String) {
        organization.categoryPaths[name] = path.isEmpty ? nil : path
        if TorrentSettings.relocateOnPathChange { organization.autoManaged.forEach(relocate) }
        changed()
    }

    func categoryPath(_ name: String) -> String? { organization.categoryPaths[name] }

    /// qBittorrent-style monitoring: pause a seeding torrent once it hits its share-ratio or
    /// seeding-time limit (per-torrent override if set, otherwise the global setting).
    private func enforceSeedingLimits() {
        let globalRatio = TorrentSettings.maxRatioEnabled ? TorrentSettings.maxRatio : nil
        let globalMinutes = TorrentSettings.maxSeedingMinutesEnabled ? TorrentSettings.maxSeedingMinutes : nil
        let globalIdle = TorrentSettings.maxInactiveMinutesEnabled ? TorrentSettings.maxInactiveMinutes : nil
        guard globalRatio != nil || globalMinutes != nil || globalIdle != nil || !organization.ratioLimits.isEmpty
                || !organization.seedTimeLimits.isEmpty || !organization.inactiveLimits.isEmpty else { return }

        for (hash, torrent) in byHash where torrent.state.isSeeding {
            let ratioLimit: Double? = {
                if let own = torrent.ratioLimit { return own < 0 ? nil : own }   // <0 = no limit
                return globalRatio
            }()
            let minutesLimit: Int? = {
                if let own = torrent.seedTimeLimit { return own < 0 ? nil : own }
                return globalMinutes
            }()
            let hitRatio = ratioLimit.map { torrent.ratio >= $0 } ?? false
            let hitTime = minutesLimit.map { torrent.seedingTime >= $0 * 60 } ?? false
            let idleLimit: Int? = {
                if let own = torrent.inactiveSeedTimeLimit { return own < 0 ? nil : own }
                return globalIdle
            }()
            // Without a transfer since launch, it has been idle for as long as it has seeded.
            let idle = min(torrent.idleSeconds ?? .max, torrent.seedingTime)
            let hitIdle = idleLimit.map { idle >= $0 * 60 } ?? false
            guard hitRatio || hitTime || hitIdle else { continue }
            switch torrent.limitAction ?? TorrentSettings.shareLimitAction {
            case .stop: bridge.pause(hash)
            // Its files would never get to their folder, or its program wouldn't run. The event for the end can come a poll later.
            case .remove where organization.finishPaths[hash] != nil: break
            case .remove where isStillFinishing(torrent), .removeWithFiles where isStillFinishing(torrent): break
            case .remove: remove(torrent.id, files: .keep)
            case .removeWithFiles: remove(torrent.id, files: .erase)
            case .superSeed: if !torrent.superSeeding { bridge.setSuperSeeding(hash, enabled: true) }
            }
        }
    }

    private func isStillFinishing(_ torrent: Torrent) -> Bool {
        isFinishing?(torrent.hash) == true || (torrent.completedOn?.timeIntervalSinceNow ?? -60) > -5
    }

    func renameTorrent(_ id: Torrent.ID, name: String) {
        guard let hash = hash(for: id) else { return }
        organization.names[hash] = name.isEmpty ? nil : name
        byHash[hash]?.name = name
        changed()
    }

    func setCategory(_ id: Torrent.ID, category rawCategory: String) {
        guard let hash = hash(for: id) else { return }
        // Trim so the table's "New Category" path can't create a near-duplicate that differs
        // from a sidebar-created one only by surrounding whitespace (createCategory trims too).
        let category = rawCategory.trimmingCharacters(in: .whitespacesAndNewlines)
        organization.categories[hash] = category.isEmpty ? nil : category
        if !category.isEmpty { organization.knownCategories.insert(category) }
        byHash[hash]?.category = category
        if TorrentSettings.relocateOnCategoryChange { relocate(hash) }
        changed()
    }

    func createCategory(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        organization.knownCategories.insert(trimmed)
        changed()
    }

    func deleteCategory(_ name: String) {
        organization.knownCategories.remove(name)
        organization.categoryPaths[name] = nil
        for (hash, torrent) in byHash where torrent.category == name {
            organization.categories[hash] = nil
            byHash[hash]?.category = ""       // torrents fall back to Uncategorized
        }
        changed()
    }

    /// Categories shown in the UI: those assigned to torrents plus any empty ones created.
    func allCategoryNames() -> [String] {
        let assigned = byHash.values.compactMap { $0.category.isEmpty ? nil : $0.category }
        return Array(organization.knownCategories.union(assigned)).sorted()
    }

    func setTags(_ id: Torrent.ID, tags: [String]) {
        guard let hash = hash(for: id) else { return }
        organization.tags[hash] = tags.isEmpty ? nil : tags
        organization.knownTags.formUnion(tags)
        byHash[hash]?.tags = tags
        changed()
    }

    func magnetLink(for id: Torrent.ID) -> String? {
        guard let hash = hash(for: id) else { return nil }
        return bridge.magnetLink(for: hash)
    }

    func inspect(_ source: String, isFile: Bool) -> AddInspection? {
        let info = bridge.parseSource(source, isFile: isFile)
        guard info.valid else { return nil }
        return AddInspection(infoHash: info.infoHash,
                             name: info.name,
                             trackers: info.trackers,
                             existingID: byHash[info.infoHash]?.id,
                             hasMetadata: info.hasMetadata,
                             infoHashV1: info.infoHashV1,
                             infoHashV2: info.infoHashV2,
                             totalSize: info.totalSize,
                             comment: info.comment,
                             creationDate: info.creationDate > 0 ? Date(timeIntervalSince1970: TimeInterval(info.creationDate)) : nil,
                             files: info.files.map { AddFile(path: $0.path, size: $0.size, isPadding: $0.isPadding) })
    }

    func mergeTrackers(_ id: Torrent.ID, trackers: [String]) {
        command(id) { bridge.addTrackers($0, urls: trackers) }
    }

    func importTorrents(_ torrents: [QBittorrentLibrary.Entry], categories: [String: String], tags: [String], startRunning: Bool) {
        organization.knownTags.formUnion(tags)
        for (name, path) in categories {
            organization.knownCategories.insert(name)
            if !path.isEmpty, organization.categoryPaths[name] == nil { organization.categoryPaths[name] = path }
        }
        for entry in torrents where byHash[entry.id] == nil {
            guard let hash = bridge.importQBittorrentResume(entry.resumeFile.path, metadata: entry.metadataFile?.path,
                                                 stopped: entry.isStopped || !startRunning) else { continue }
            if !entry.category.isEmpty {
                organization.categories[hash] = entry.category
                organization.knownCategories.insert(entry.category)
            }
            if !entry.tags.isEmpty { organization.tags[hash] = entry.tags }
            if !entry.customName.isEmpty { organization.names[hash] = entry.customName }
            organization.ratioLimits[hash] = entry.ratioLimit
            organization.seedTimeLimits[hash] = entry.seedTimeLimit
            if entry.firstLastPiece { organization.firstLastPiece.insert(hash) }
            if entry.progress < 1, !entry.finalPath.isEmpty, entry.finalPath != entry.currentPath {
                organization.finishPaths[hash] = entry.finalPath
            }
        }
        saveOrganization()
        onChange?()
        pollSoon()
    }

    func removeTrackers(_ id: Torrent.ID, urls: [String]) {
        command(id) { bridge.removeTrackers($0, urls: urls) }
    }

    func reloadSettings() { applyConfig() }

    // MARK: - Helpers

    func hash(for id: Torrent.ID) -> String? {
        byHash.first(where: { $0.value.id == id })?.key
    }

    /// Re-derive the published array from `byHash` so an optimistic edit (rename, category,
    /// tags, limits…) is visible at once, instead of waiting for the next poll's `tick()`.
    func publish() {
        torrents = order.compactMap { byHash[$0] }
    }

    /// KiB/s → bytes/s as a non-trapping `Int32` (libtorrent's limit type). The KiB value is
    /// clamped first so neither the `* 1024` (on `Int`) nor the `Int32` conversion can trap.
    private static func rateBytes(kiB: Int) -> Int32 {
        let maxKiB = Int(Int32.max) / 1024
        return Int32(min(max(kiB, 0), maxKiB) * 1024)
    }

    private func applyConfig() {
        let config = LTSessionConfig()
        config.settings = SessionSettings.all()
        config.appendIncompleteSuffix = TorrentSettings.appendIncompleteSuffix
        config.listenPort = Int32(clamping: TorrentSettings.listenPort)
        config.portForwarding = TorrentSettings.portForwarding

        let alt = TorrentSettings.useAltSpeedLimits
        let downKiB = alt ? TorrentSettings.altDownloadKiB : TorrentSettings.globalDownloadKiB
        let upKiB = alt ? TorrentSettings.altUploadKiB : TorrentSettings.globalUploadKiB

        // Every conversion is non-trapping: a too-large (or pasted) settings value is
        // persisted, and applyConfig() runs again from init(), so a trap here would crash
        // the app on every launch until defaults were cleared.
        config.downloadLimit = Self.rateBytes(kiB: downKiB)
        config.uploadLimit = Self.rateBytes(kiB: upKiB)
        config.maxConnections = Int32(clamping: TorrentSettings.maxConnections)
        config.maxUploads = Int32(clamping: TorrentSettings.maxUploads)
        config.rateLimitOverhead = TorrentSettings.rateLimitOverhead
        config.rateLimitUTP = TorrentSettings.rateLimitUTP
        config.rateLimitLAN = TorrentSettings.rateLimitLAN
        config.enableDHT = TorrentSettings.enableDHT
        config.enableLSD = TorrentSettings.enableLSD
        config.encryptionMode = Int32(clamping: TorrentSettings.encryptionMode)
        config.anonymousMode = TorrentSettings.anonymousMode
        config.queueingEnabled = TorrentSettings.queueingEnabled
        config.maxActiveDownloads = Int32(clamping: TorrentSettings.maxActiveDownloads)
        config.maxActiveUploads = Int32(clamping: TorrentSettings.maxActiveUploads)
        config.maxActiveTotal = Int32(clamping: TorrentSettings.maxActiveTotal)
        bridge.applySettings(config)

        let limits = [TorrentSettings.maxConnectionsPerTorrent, TorrentSettings.maxUploadsPerTorrent]
        if limits != appliedTorrentLimits {
            appliedTorrentLimits = limits
            bridge.setMaxConnections(Int32(clamping: limits[0]), maxUploads: Int32(clamping: limits[1]))
        }
        if [TorrentSettings.ipFilterPath ?? ""] + TorrentSettings.bannedPeers != appliedIPFilter { reloadIPFilter { _ in } }

        // Torrents that follow their category follow the default folder too.
        let paths = [TorrentSettings.downloadPath, String(TorrentSettings.useSubcategories)]
        if !appliedPaths.isEmpty, paths != appliedPaths, TorrentSettings.relocateOnPathChange {
            organization.autoManaged.forEach(relocate)
            changed()
        }
        appliedPaths = paths
    }

    func reloadIPFilter(completion: @escaping (Int?) -> Void) {
        let path = TorrentSettings.ipFilterPath, banned = TorrentSettings.bannedPeers
        appliedIPFilter = [path ?? ""] + banned
        // A list can have half a million ranges.
        filterQueue.async { [weak self, bridge] in
            let count = bridge.applyIPFilter(path, banned: banned)
            DispatchQueue.main.async {
                if let path {
                    let name = (path as NSString).lastPathComponent
                    self?.onEvents?([EngineEvent(kind: .log, level: count < 0 ? .warning : .normal, hash: nil,
                                                 message: count < 0 ? "The IP filter \u{201C}\(name)\u{201D} can\u{2019}t be read." : "IP filter applied: \(count) ranges.",
                                                 date: .now)])
                }
                completion(count < 0 ? nil : count)
            }
        }
    }

    private func loadOrganization() {
        guard let data = try? Data(contentsOf: organizationURL),
              let decoded = try? JSONDecoder().decode(Organization.self, from: data) else { return }
        organization = decoded
    }

    private func saveTotals() {
        let totals = UserTotals(download: pastTotals.download + sessionTotals.download, upload: pastTotals.upload + sessionTotals.upload)
        try? JSONEncoder().encode(totals).write(to: totalsURL, options: .atomic)
    }

    /// Saves an edit and shows it at once, instead of at the next poll.
    func changed() {
        saveOrganization()
        publish()
        onChange?()
    }

    func updateTorrent(_ hash: String, _ body: (inout Torrent) -> Void) {
        if var torrent = byHash[hash] { body(&torrent); byHash[hash] = torrent }
    }

    func saveOrganization() {
        guard let data = try? JSONEncoder().encode(organization) else { return }
        try? data.write(to: organizationURL, options: .atomic)
    }

    private static func mapState(_ code: Int32) -> TorrentState {
        switch code {
        case 0: return .downloading
        case 1: return .stalledDownloading
        case 2: return .uploading
        case 3: return .stalledUploading
        case 4: return .pausedDownload
        case 5: return .pausedUpload
        case 6: return .checking
        case 7: return .error
        case 8: return .downloadingMetadata
        case 9: return .queuedDownload
        case 10: return .queuedUpload
        case 11: return .moving
        default: return .downloading
        }
    }

    static func mapPriority(_ priority: Int32) -> FilePriority {
        switch priority {
        case 0: return .skip
        case 7...: return .maximal
        case 5...6: return .high
        default: return .normal
        }
    }

    private func recordSpeedSample(download: Int64, upload: Int64) {
        downloadSamples.append(download)
        uploadSamples.append(upload)
        if downloadSamples.count > 60 { downloadSamples.removeFirst() }
        if uploadSamples.count > 60 { uploadSamples.removeFirst() }
        let count = downloadSamples.count
        speedHistory = (0..<count).map { i in
            SpeedSample(secondsAgo: count - 1 - i, download: downloadSamples[i], upload: uploadSamples[i])
        }
    }
}
