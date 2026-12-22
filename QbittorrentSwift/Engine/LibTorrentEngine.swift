import Foundation

/// Drives a real libtorrent session through `LTEngineBridge`, polling once a second and
/// mapping the snapshot onto the app's models with stable identities. Categories, tags and
/// custom names — which libtorrent has no concept of — are kept here and persisted.
final class LibTorrentEngine: TorrentEngine {
    private(set) var torrents: [Torrent] = []
    private(set) var speedHistory: [SpeedSample] = []
    private(set) var stats: SessionStats = .zero

    var onChange: (() -> Void)?

    private let bridge: LTEngineBridge
    private var timer: Timer?
    private var ticks = 0

    // Stable identity across polls.
    private var byHash: [String: Torrent] = [:]
    private var order: [String] = []
    private var fileIDs: [String: [TorrentFile.ID]] = [:]           // per torrent: stable id per file index
    private var dirIDs: [String: [String: TorrentFile.ID]] = [:]    // per torrent: stable id per directory path
    private var fileGroup: [TorrentFile.ID: (hash: String, indices: [Int])] = [:]  // node → covered file indices
    private var detailFocus: Torrent.ID?

    private var downloadSamples: [Int64] = []
    private var uploadSamples: [Int64] = []

    // App-level organization layer.
    private struct Organization: Codable {
        var categories: [String: String] = [:]
        var tags: [String: [String]] = [:]
        var names: [String: String] = [:]
        var ratioLimits: [String: Double] = [:]   // per hash; <0 = unlimited, absent = use global
        var seedTimeLimits: [String: Int] = [:]    // minutes; <0 = unlimited, absent = use global
        var firstLastPiece: Set<String> = []       // hashes with first/last-piece priority on
        var categoryPaths: [String: String] = [:]  // category name → default save path
        var knownCategories: Set<String> = []       // categories that persist even with no torrents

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
        }
    }
    private var organization = Organization()
    private let organizationURL: URL

    /// Well-seeded, Creative Commons. Prefilled in the Add sheet and auto-added when
    /// QBT_DEMO_MAGNET is set, so the live engine has something to show without manual input.
    static let demoMagnet = "magnet:?xt=urn:btih:dd8255ecdc7ca55fb0bbf81323d87062db1f6d1c&dn=Big+Buck+Bunny&tr=udp%3A%2F%2Ftracker.opentrackr.org%3A1337%2Fannounce&tr=udp%3A%2F%2Fexplodie.org%3A6969&tr=udp%3A%2F%2Fopen.demonii.com%3A1337%2Fannounce&tr=udp%3A%2F%2Ftracker.openbittorrent.com%3A6969%2Fannounce"

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("QbittorrentSwift", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        organizationURL = support.appendingPathComponent("organization.json")

        bridge = LTEngineBridge(defaultSavePath: TorrentSettings.downloadPath)
        loadOrganization()
        applyConfig()
    }

    deinit {
        timer?.invalidate()
        bridge.saveAllResumeData()
    }

    func start() {
        if ProcessInfo.processInfo.environment["QBT_DEMO_MAGNET"] != nil {
            addMagnet(Self.demoMagnet)
        }
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        tick()
    }

    private func tick() {
        let snapshot = bridge.refresh()
        stats = SessionStats(dhtNodes: snapshot.dhtNodes,
                             downloadSpeed: snapshot.downloadRate,
                             downloadSession: snapshot.totalDownload,
                             uploadSpeed: snapshot.uploadRate,
                             uploadSession: snapshot.totalUpload)

        var present = Set<String>()
        var newOrder: [String] = []
        for info in snapshot.torrents {
            let hash = info.infoHash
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
        }
        let departed = order.filter { !present.contains($0) }
        for hash in departed {
            byHash[hash] = nil
            fileIDs[hash] = nil
            dirIDs[hash] = nil
        }
        // Drop the departed torrents' file/dir nodes so fileGroup doesn't grow without
        // bound across add/remove churn (each re-add mints fresh node UUIDs).
        if !departed.isEmpty {
            let gone = Set(departed)
            fileGroup = fileGroup.filter { !gone.contains($0.value.hash) }
        }
        order = newOrder

        // Fetch the (potentially large) peer list only for the torrent on screen.
        if let focus = detailFocus, let hash = hash(for: focus), var torrent = byHash[hash] {
            torrent.peers = bridge.peers(for: hash).map {
                Peer(ip: $0.ip, port: Int($0.port), countryFlag: "", connection: $0.connection,
                     flags: $0.flags, client: $0.client, progress: $0.progress,
                     downSpeed: $0.downSpeed, upSpeed: $0.upSpeed,
                     downloaded: $0.downloaded, uploaded: $0.uploaded)
            }
            byHash[hash] = torrent
        }

        torrents = order.compactMap { byHash[$0] }

        enforceSeedingLimits()

        recordSpeedSample(download: snapshot.downloadRate, upload: snapshot.uploadRate)

        ticks += 1
        if ticks % 15 == 0 { bridge.saveAllResumeData() }

        onChange?()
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
        torrent.infoHashV1 = info.infoHashV1
        torrent.infoHashV2 = info.infoHashV2
        torrent.comment = info.comment
        torrent.createdBy = info.createdBy
        torrent.creationDate = info.creationDate > 0 ? Date(timeIntervalSince1970: TimeInterval(info.creationDate)) : nil
        torrent.pieceCount = Int(info.numPieces)
        torrent.pieceLength = info.pieceLength
        torrent.piecesHave = Int(info.piecesHave)
        torrent.wasted = info.wasted
        torrent.connectionsCurrent = Int(info.connectionsCurrent)
        torrent.connectionsLimit = Int(info.connectionsLimit)
        torrent.downloadLimit = info.downloadLimit
        torrent.uploadLimit = info.uploadLimit
        if info.addedTime > 0 { torrent.addedOn = Date(timeIntervalSince1970: TimeInterval(info.addedTime)) }
        torrent.completedOn = info.completedTime > 0 ? Date(timeIntervalSince1970: TimeInterval(info.completedTime)) : nil
        torrent.category = organization.categories[info.infoHash] ?? ""
        torrent.tags = organization.tags[info.infoHash] ?? []
        torrent.seedingTime = Int(info.seedingTime)
        torrent.ratioLimit = organization.ratioLimits[info.infoHash]
        torrent.seedTimeLimit = organization.seedTimeLimits[info.infoHash]
        torrent.firstLastPiece = organization.firstLastPiece.contains(info.infoHash)
        torrent.files = makeFiles(info.files, hash: info.infoHash)
        torrent.trackers = info.trackers.map {
            TrackerInfo(tier: $0.tier == 0 ? "" : String($0.tier), url: $0.url,
                        status: $0.working ? .working : .updating,
                        peers: 0, seeds: 0, leeches: 0, downloaded: 0, message: "")
        }
    }

    /// Builds the content tree from libtorrent's flat file list (paths are like
    /// "Root/Sub/file.ext"). Leaves carry the real per-file stats; directories aggregate
    /// their descendants. Both leaf and directory ids are stable across polls so the
    /// outline's expansion state and selection survive each refresh.
    private func makeFiles(_ files: [LTFileInfo], hash: String) -> [TorrentFile] {
        if fileIDs[hash]?.count != files.count {
            fileIDs[hash] = files.map { _ in UUID() }
            dirIDs[hash] = [:]
        }
        let ids = fileIDs[hash] ?? []

        final class Node {
            let name: String
            let path: String
            var index: Int?
            var info: LTFileInfo?
            var children: [String: Node] = [:]
            var order: [String] = []
            init(name: String, path: String) { self.name = name; self.path = path }
        }

        let root = Node(name: "", path: "")
        for (index, file) in files.enumerated() {
            let components = (file.path as String).split(separator: "/").map(String.init)
            guard !components.isEmpty else { continue }
            var node = root
            var pathSoFar = ""
            for (depth, component) in components.enumerated() {
                pathSoFar = pathSoFar.isEmpty ? component : pathSoFar + "/" + component
                if let existing = node.children[component] {
                    node = existing
                } else {
                    let child = Node(name: component, path: pathSoFar)
                    node.children[component] = child
                    node.order.append(component)
                    node = child
                }
                if depth == components.count - 1 { node.index = index; node.info = file }
            }
        }

        func convert(_ node: Node) -> TorrentFile {
            if let index = node.index, let info = node.info {  // leaf
                let id = index < ids.count ? ids[index] : UUID()
                fileGroup[id] = (hash, [index])
                return TorrentFile(id: id, name: node.name, size: info.size, progress: info.progress,
                                   priority: Self.mapPriority(info.priority), isDirectory: false,
                                   children: nil, relativePath: node.path,
                                   isSelected: info.priority != 0, availability: info.availability)
            }
            let kids = node.order.compactMap { node.children[$0] }.map(convert)
            let id = dirID(hash: hash, path: node.path)
            fileGroup[id] = (hash, kids.flatMap { fileGroup[$0.id]?.indices ?? [] })
            let size = kids.reduce(Int64(0)) { $0 + $1.size }
            let done = kids.reduce(0.0) { $0 + Double($1.size) * $1.progress }
            let avail = size > 0 ? kids.reduce(0.0) { $0 + Double($1.size) * $1.availability } / Double(size) : 0
            let uniform = kids.first.map { first in kids.allSatisfy { $0.priority == first.priority } } ?? false
            return TorrentFile(id: id, name: node.name, size: size,
                               progress: size > 0 ? done / Double(size) : 0,
                               priority: uniform ? (kids.first?.priority ?? .normal) : .normal,
                               isDirectory: true, children: kids, relativePath: node.path,
                               isSelected: kids.allSatisfy { $0.isSelected }, availability: avail)
        }

        return root.order.compactMap { root.children[$0] }.map(convert)
    }

    private func dirID(hash: String, path: String) -> TorrentFile.ID {
        if let existing = dirIDs[hash]?[path] { return existing }
        let id = UUID()
        dirIDs[hash, default: [:]][path] = id
        return id
    }

    private static func findFile(in files: [TorrentFile], id: TorrentFile.ID) -> TorrentFile? {
        for file in files {
            if file.id == id { return file }
            if let children = file.children, let found = findFile(in: children, id: id) { return found }
        }
        return nil
    }

    // MARK: - Actions

    func addMagnet(_ uri: String) { addTorrent(uri, isFile: false, options: AddOptions()) }

    func addTorrent(_ source: String, isFile: Bool, options: AddOptions) {
        let opts = LTAddOptions()
        opts.savePath = options.savePath ?? TorrentSettings.downloadPath
        // A category with its own save path wins when the user left the path on the default
        // (Automatic mode); an explicit manual path is left untouched.
        if !options.category.isEmpty, let categoryPath = organization.categoryPaths[options.category],
           !categoryPath.isEmpty, opts.savePath == TorrentSettings.downloadPath {
            opts.savePath = categoryPath
        }
        opts.startStopped = options.startStopped
        opts.sequential = options.sequential
        opts.skipHashCheck = options.skipHashCheck
        opts.preallocate = options.preallocate
        opts.contentLayout = Int32(options.contentLayout.rawValue)
        if !options.filePriorities.isEmpty {
            opts.filePriorities = options.filePriorities.map { NSNumber(value: $0) }
        }

        // Pre-seed category/tags keyed by info hash so they appear as soon as the torrent does.
        if !options.category.isEmpty || !options.tags.isEmpty {
            let info = bridge.parseSource(source, isFile: isFile)
            if info.valid {
                if !options.category.isEmpty { organization.categories[info.infoHash] = options.category }
                if !options.tags.isEmpty { organization.tags[info.infoHash] = options.tags }
                saveOrganization()
            }
        }

        if isFile { bridge.addTorrentFile(source, options: opts) }
        else { bridge.addMagnet(source, options: opts) }
    }

    func pause(_ id: Torrent.ID) { if let hash = hash(for: id) { bridge.pause(hash) } }
    func resume(_ id: Torrent.ID) { if let hash = hash(for: id) { bridge.resume(hash) } }
    func forceStart(_ id: Torrent.ID) { if let hash = hash(for: id) { bridge.forceStart(hash) } }
    func forceRecheck(_ id: Torrent.ID) { if let hash = hash(for: id) { bridge.forceRecheck(hash) } }
    func forceReannounce(_ id: Torrent.ID) { if let hash = hash(for: id) { bridge.forceReannounce(hash) } }

    func remove(_ id: Torrent.ID, deleteFiles: Bool) {
        guard let hash = hash(for: id) else { return }
        bridge.remove(hash, deleteFiles: deleteFiles)
        organization.categories[hash] = nil
        organization.tags[hash] = nil
        organization.names[hash] = nil
        organization.ratioLimits[hash] = nil
        organization.seedTimeLimits[hash] = nil
        organization.firstLastPiece.remove(hash)
        saveOrganization()
    }

    func setLocation(_ id: Torrent.ID, path: String) { if let hash = hash(for: id) { bridge.setLocation(hash, path: path) } }
    func setSequential(_ id: Torrent.ID, enabled: Bool) { if let hash = hash(for: id) { bridge.setSequential(hash, enabled: enabled) } }
    func setDownloadLimit(_ id: Torrent.ID, bytesPerSecond: Int) { if let hash = hash(for: id) { bridge.setDownloadLimit(hash, bytesPerSecond: Int32(clamping: bytesPerSecond)) } }
    func setUploadLimit(_ id: Torrent.ID, bytesPerSecond: Int) { if let hash = hash(for: id) { bridge.setUploadLimit(hash, bytesPerSecond: Int32(clamping: bytesPerSecond)) } }

    func toggleFileSelection(torrentID: Torrent.ID, fileID: TorrentFile.ID) {
        guard let group = fileGroup[fileID], let torrent = byHash[group.hash],
              let node = Self.findFile(in: torrent.files, id: fileID) else { return }
        let priority: Int32 = node.isSelected ? 0 : 4   // a folder toggles all its files at once
        for index in group.indices {
            bridge.setFilePriority(group.hash, fileIndex: Int32(index), priority: priority)
        }
    }

    func setAllFiles(torrentID: Torrent.ID, selected: Bool) {
        guard let hash = hash(for: torrentID) else { return }
        let count = fileIDs[hash]?.count ?? 0
        for index in 0..<count {
            bridge.setFilePriority(hash, fileIndex: Int32(index), priority: selected ? 4 : 0)
        }
    }

    func setFilePriority(torrentID: Torrent.ID, fileID: TorrentFile.ID, priority: FilePriority) {
        guard let group = fileGroup[fileID] else { return }   // a folder applies to all its files
        let raw = Int32(Self.priorityValue(priority))
        for index in group.indices {
            bridge.setFilePriority(group.hash, fileIndex: Int32(index), priority: raw)
        }
    }

    private static func priorityValue(_ priority: FilePriority) -> Int {
        switch priority {
        case .skip: 0
        case .normal: 4
        case .high: 6
        case .maximal: 7
        }
    }

    func renameFile(torrentID: Torrent.ID, fileID: TorrentFile.ID, newName: String) {
        guard let group = fileGroup[fileID], let index = group.indices.first,
              let file = Self.findFile(in: byHash[group.hash]?.files ?? [], id: fileID),
              !file.isDirectory else { return }
        let parent = (file.relativePath as NSString).deletingLastPathComponent
        let newPath = parent.isEmpty ? newName : parent + "/" + newName
        bridge.renameFile(group.hash, fileIndex: Int32(index), toPath: newPath)
    }

    func setDetailFocus(_ id: Torrent.ID?) { detailFocus = id }

    func queueMove(_ id: Torrent.ID, _ move: QueueMove) {
        guard let hash = hash(for: id) else { return }
        switch move {
        case .top: bridge.queueTop(hash)
        case .up: bridge.queueUp(hash)
        case .down: bridge.queueDown(hash)
        case .bottom: bridge.queueBottom(hash)
        }
    }

    func setRatioLimit(_ id: Torrent.ID, ratio: Double?) {
        guard let hash = hash(for: id) else { return }
        organization.ratioLimits[hash] = ratio
        byHash[hash]?.ratioLimit = ratio
        saveOrganization()
        publish()
        onChange?()
    }

    func setSeedTimeLimit(_ id: Torrent.ID, minutes: Int?) {
        guard let hash = hash(for: id) else { return }
        organization.seedTimeLimits[hash] = minutes
        byHash[hash]?.seedTimeLimit = minutes
        saveOrganization()
        publish()
        onChange?()
    }

    func setFirstLastPiece(_ id: Torrent.ID, enabled: Bool) {
        guard let hash = hash(for: id) else { return }
        if enabled { organization.firstLastPiece.insert(hash) } else { organization.firstLastPiece.remove(hash) }
        byHash[hash]?.firstLastPiece = enabled
        bridge.setFirstLastPiecePriority(hash, enabled: enabled)
        saveOrganization()
        publish()
        onChange?()
    }

    @discardableResult
    func exportTorrent(_ id: Torrent.ID, to path: String) -> Bool {
        guard let hash = hash(for: id) else { return false }
        return bridge.exportTorrent(hash, toPath: path)
    }

    func setCategoryPath(_ name: String, path: String) {
        organization.categoryPaths[name] = path.isEmpty ? nil : path
        saveOrganization()
        publish()
        onChange?()
    }

    func categoryPath(_ name: String) -> String? { organization.categoryPaths[name] }

    /// qBittorrent-style monitoring: pause a seeding torrent once it hits its share-ratio or
    /// seeding-time limit (per-torrent override if set, otherwise the global setting).
    private func enforceSeedingLimits() {
        let globalRatio = TorrentSettings.maxRatioEnabled ? TorrentSettings.maxRatio : nil
        let globalMinutes = TorrentSettings.maxSeedingMinutesEnabled ? TorrentSettings.maxSeedingMinutes : nil
        guard globalRatio != nil || globalMinutes != nil
                || !organization.ratioLimits.isEmpty || !organization.seedTimeLimits.isEmpty else { return }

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
            if hitRatio || hitTime { bridge.pause(hash) }
        }
    }

    func renameTorrent(_ id: Torrent.ID, name: String) {
        guard let hash = hash(for: id) else { return }
        organization.names[hash] = name.isEmpty ? nil : name
        byHash[hash]?.name = name
        saveOrganization()
        publish()
        onChange?()
    }

    func setCategory(_ id: Torrent.ID, category rawCategory: String) {
        guard let hash = hash(for: id) else { return }
        // Trim so the table's "New Category" path can't create a near-duplicate that differs
        // from a sidebar-created one only by surrounding whitespace (createCategory trims too).
        let category = rawCategory.trimmingCharacters(in: .whitespacesAndNewlines)
        organization.categories[hash] = category.isEmpty ? nil : category
        if !category.isEmpty { organization.knownCategories.insert(category) }
        byHash[hash]?.category = category
        saveOrganization()
        publish()
        onChange?()
    }

    func createCategory(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        organization.knownCategories.insert(trimmed)
        saveOrganization()
        publish()
        onChange?()
    }

    func deleteCategory(_ name: String) {
        organization.knownCategories.remove(name)
        organization.categoryPaths[name] = nil
        for (hash, torrent) in byHash where torrent.category == name {
            organization.categories[hash] = nil
            byHash[hash]?.category = ""       // torrents fall back to Uncategorized
        }
        saveOrganization()
        publish()
        onChange?()
    }

    /// Categories shown in the UI: those assigned to torrents plus any empty ones created.
    func allCategoryNames() -> [String] {
        let assigned = byHash.values.compactMap { $0.category.isEmpty ? nil : $0.category }
        return Array(organization.knownCategories.union(assigned)).sorted()
    }

    func setTags(_ id: Torrent.ID, tags: [String]) {
        guard let hash = hash(for: id) else { return }
        organization.tags[hash] = tags.isEmpty ? nil : tags
        byHash[hash]?.tags = tags
        saveOrganization()
        publish()
        onChange?()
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
                             files: info.files.map { AddFile(path: $0.path, size: $0.size) })
    }

    func mergeTrackers(_ id: Torrent.ID, trackers: [String]) {
        guard let hash = hash(for: id) else { return }
        bridge.addTrackers(hash, urls: trackers)
    }

    func reloadSettings() { applyConfig() }

    // MARK: - Helpers

    private func hash(for id: Torrent.ID) -> String? {
        byHash.first(where: { $0.value.id == id })?.key
    }

    /// Re-derive the published array from `byHash` so an optimistic edit (rename, category,
    /// tags, limits…) is visible at once, instead of waiting for the next poll's `tick()`.
    private func publish() {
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
    }

    private func loadOrganization() {
        guard let data = try? Data(contentsOf: organizationURL),
              let decoded = try? JSONDecoder().decode(Organization.self, from: data) else { return }
        organization = decoded
    }

    private func saveOrganization() {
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
        default: return .downloading
        }
    }

    private static func mapPriority(_ priority: Int32) -> FilePriority {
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
