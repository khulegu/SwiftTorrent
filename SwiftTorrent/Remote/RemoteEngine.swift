import Foundation

/// The torrents of a qBittorrent on another computer. It asks the server what changed every
/// second or two, and passes the commands on. Everything here runs on the main thread, except
/// the requests themselves.
final class RemoteEngine: TorrentEngine {
    enum Status: Equatable {
        case connecting, connected
        case failed(RemoteError)
    }

    let server: RemoteServer
    private let client: RemoteClient
    /// Reads torrent files and magnet links, which needs no server.
    private let parser: TorrentEngine

    private(set) var status = Status.connecting
    private(set) var version = ""
    /// What kind of computer it is, nil when nothing tells.
    private(set) var kind: RemoteKind?
    private var apiVersion: [Int] = []
    private var preferences: [String: Any] = [:]
    /// Whether `addDefaults` are the server's own.
    var knowsDefaults: Bool { !preferences.isEmpty }

    private(set) var torrents: [Torrent] = []
    var speedHistory: [SpeedSample] { [] }
    private(set) var stats = SessionStats.zero
    var onChange: (() -> Void)?
    var onEvents: (([EngineEvent]) -> Void)?
    /// A command the server refused, in words for the person.
    /// Why a command didn't work, and whether it had reached the server.
    var onFailure: ((_ reason: String, _ wasSent: Bool) -> Void)?
    /// Commands from while there was no connection.
    private var unsent: [Command] = []
    /// They go again as soon as there is a connection.
    private var resending: [Command] = []

    // What the server has told so far. Its answers only hold what changed since the last one.
    private var answerID = 0
    /// What was changed here in advance may be wrong, so the next answer has to hold everything.
    private var needsEverything = false
    private var fields: [String: [String: Any]] = [:]   // by hash
    private var byHash: [String: Torrent] = [:]
    private var hashes: [Torrent.ID: String] = [:]
    private var order: [String] = []
    private var serverState: [String: Any] = [:]
    private var categories: [String: String] = [:]      // name → folder
    private var tags: Set<String> = []
    private var trackers: [String: [String]] = [:]      // address → hashes
    private var trackersByHash: [String: [String]] = [:]

    /// What is only asked for the torrent on screen.
    private struct Details {
        var properties: [String: Any] = [:]
        /// nil until the server has told them. Until then the torrent has the addresses that are known anyway.
        var trackers: [TrackerInfo]?
        var peers: [Peer] = []
        var webSeeds: [String] = []
        var files: [FileTree.Entry] = []
        var tree = FileTree()
        var pieces = PieceMap()
    }
    private var focus: String?
    private var details: [String: Details] = [:]
    private var detailsTask: Task<Void, Never>?

    private var loop: Task<Void, Never>?
    private var nap: Task<Void, Never>?
    private var isDue = false

    private struct Command {
        var path: String
        var fields: [String: String]
        var hashes: [String] = []
        var work: (() async throws -> Void)?
    }
    private var commands: [Command] = []
    private var worker: Task<Void, Never>?
    private var limitsToSend: Set<String> = []
    private var isPublishing = false

    private var metadataFiles: [String: String] = [:]
    private var metadataTasks: [String: Task<Void, Never>] = [:]

    /// - Parameter old: the last connection to this server. Its torrents show at once, until the server has told what changed.
    init(server: RemoteServer, secret: String, parser: TorrentEngine, after old: RemoteEngine? = nil) {
        self.server = server
        let old = old.flatMap { !$0.version.isEmpty && $0.client.isSameWayIn(server, secret) ? $0 : nil }
        self.client = RemoteClient(server: server, secret: secret, cookies: old?.client.cookies ?? [])
        self.parser = parser
        if let old { remember(old) }
    }

    /// From an earlier connection, and not yet compared with the server.
    private(set) var isFromMemory = false

    private func remember(_ old: RemoteEngine) {
        isFromMemory = true
        (version, kind, apiVersion, preferences) = (old.version, old.kind, old.apiVersion, old.preferences)
        (answerID, fields, byHash, hashes, order) = (old.answerID, old.fields, old.byHash, old.hashes, old.order)
        (serverState, categories, tags, trackers, trackersByHash) = (old.serverState, old.categories, old.tags, old.trackers, old.trackersByHash)
        // What it still has to send isn't in any answer yet.
        needsEverything = old.needsEverything || old.worker != nil
        // Without the peers and files of then.
        old.details.keys.forEach(rebuild)
        publish()
    }

    // MARK: - Connection

    func start() {
        loop?.cancel()
        loop = Task { @MainActor [weak self] in
            var failures = 0
            while !Task.isCancelled, let self {
                let wait: Double
                do {
                    if self.status == .connected { try await self.refresh() } else { try await self.begin() }
                    failures = 0
                    wait = min(max(Double(self.number(self.serverState["refresh_interval"])) / 1000, 1), 5)
                } catch {
                    guard !Task.isCancelled, !(error is CancellationError) else { return }
                    if self.status == .connected, error as? RemoteError == .needsSignIn {
                        // The sign-in has run out, or the server was started again.
                        self.status = .connecting
                        continue
                    }
                    let reason = error as? RemoteError ?? .notQBittorrent
                    self.status = .failed(reason)
                    self.stats = .zero
                    self.onChange?()
                    guard !reason.needsPerson else { return }
                    failures += 1
                    wait = min(Double(failures) * 3, 30)
                }
                await self.sleep(wait)
            }
        }
    }

    /// - Parameter lastWork: what may still have something for the server, like a torrent file on its way here.
    func stop(after lastWork: @escaping @MainActor () async -> Void = {}) {
        loop?.cancel()
        detailsTask?.cancel()
        nap?.cancel()
        metadataTasks.values.forEach { $0.cancel() }
        onChange = nil
        onEvents = nil
        onFailure = nil
        // What was already asked for still has to reach the server, like a removal.
        resend()
        Task { @MainActor in
            await lastWork()
            await finishCommands()
            onFailure = nil   // it may keep the model that was left
            client.close()
        }
    }

    @MainActor
    func finishCommands() async { await worker?.value }

    func reconnect() {
        status = .connecting
        onChange?()
        start()
    }

    /// The first answer with torrents. After an earlier connection the sign-in may still be good, and then this is all it takes.
    @MainActor
    private func begin() async throws {
        if isFromMemory {
            do {
                try await update()
                status = .connected
                try await showNews()
                // They may have been changed meanwhile.
                if let new = try? await client.object("app/preferences") { preferences = new }
                return
            } catch let error as RemoteError where error.isRefusal || error == .needsSignIn {}
        }
        try await connect(withTorrents: true)
        try await showNews()
    }

    /// Signs in and makes sure that a usable qBittorrent answers. Also used to test an address.
    @MainActor
    func connect(withTorrents: Bool = false) async throws {
        try await client.signIn()
        // All at once: one after the other, each would be another trip to the server and back.
        async let api = client.text("app/webapiVersion")
        async let version = client.text("app/version")
        async let preferences = client.object("app/preferences")
        async let build = client.object("app/buildInfo")
        async let torrents = withTorrents ? client.object("sync/maindata", ["rid": "0"]) : [:]
        do {
            let api = try await api
            apiVersion = api.split(separator: ".").compactMap { Int($0) }
            guard !apiVersion.isEmpty, apiVersion.count == api.split(separator: ".").count else { throw RemoteError.notQBittorrent }
        } catch RemoteError.refused(404, _) {
            throw RemoteError.notQBittorrent
        }
        self.version = try await version
        guard supports(2, 0) else { throw RemoteError.tooOld(self.version) }
        self.preferences = try await preferences
        // Only for the icon, so a server that doesn't answer this is fine too.
        let platform = text((try? await build)?["platform"])
        try Task.checkCancellation()   // `try?` would go on after the switch to another server
        kind = RemoteKind(platform: platform,
                          paths: ["save_path", "temp_path", "file_log_path", "export_dir", "web_ui_https_cert_path"].map { text(self.preferences[$0]) },
                          names: [server.name, server.url?.host() ?? ""])
        answerID = 0
        if withTorrents { apply(try await torrents) }
        status = .connected
    }

    private func supports(_ version: Int...) -> Bool { !apiVersion.lexicographicallyPrecedes(version) }

    @MainActor
    private func sleep(_ seconds: Double) async {
        guard !isDue else { return }
        let nap = Task { _ = try? await Task.sleep(for: .seconds(seconds)) }
        self.nap = nap
        await nap.value
    }

    /// Asks the server right away instead of at the next turn.
    private func refreshSoon() {
        isDue = true
        nap?.cancel()
    }

    @MainActor
    private func refresh() async throws {
        try await update()
        try await showNews()
    }

    @MainActor
    private func update() async throws {
        isDue = false
        let asksForAll = needsEverything
        needsEverything = false
        do {
            apply(try await client.object("sync/maindata", ["rid": String(asksForAll ? 0 : answerID)]))
        } catch {
            if asksForAll { needsEverything = true }
            throw error
        }
    }

    @MainActor
    private func showNews() async throws {
        onChange?()
        guard let focus, byHash[focus] != nil else { return }
        do {
            try await loadDetails(focus)
        } catch let error as RemoteError where !error.isRefusal {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return   // it was removed a moment ago
        }
        onChange?()
    }

    // MARK: - Reading the answers

    private func number(_ value: Any?) -> Int64 { (value as? NSNumber)?.int64Value ?? 0 }
    private func text(_ value: Any?) -> String { value as? String ?? "" }
    private func date(_ value: Any?) -> Date? { number(value) > 0 ? Date(timeIntervalSince1970: TimeInterval(number(value))) : nil }

    private func apply(_ answer: [String: Any]) {
        answerID = Int(number(answer["rid"]))
        let isFull = answer["full_update"] as? Bool == true
        let known = Set(fields.keys)
        if isFull {
            fields = [:]
            serverState = [:]
            categories = [:]
            tags = []
            trackers = [:]
        }
        serverState.merge(answer["server_state"] as? [String: Any] ?? [:]) { $1 }
        for (name, category) in answer["categories"] as? [String: [String: Any]] ?? [:] {
            categories[name] = category["savePath"] as? String ?? categories[name] ?? ""
        }
        for name in answer["categories_removed"] as? [String] ?? [] { categories[name] = nil }
        tags.formUnion(answer["tags"] as? [String] ?? [])
        tags.subtract(answer["tags_removed"] as? [String] ?? [])

        let newTrackers = answer["trackers"] as? [String: [String]] ?? [:], goneTrackers = answer["trackers_removed"] as? [String] ?? []
        trackers.merge(newTrackers) { $1 }
        goneTrackers.forEach { trackers[$0] = nil }
        var changed: Set<String> = []
        if isFull || !newTrackers.isEmpty || !goneTrackers.isEmpty {
            var table: [String: [String]] = [:]
            for (address, hashes) in trackers where !address.isEmpty { hashes.forEach { table[$0, default: []].append(address) } }
            changed = Set(table.keys).union(trackersByHash.keys)
            trackersByHash = table.mapValues { $0.sorted() }
        }

        var events: [EngineEvent] = []
        for (hash, new) in answer["torrents"] as? [String: [String: Any]] ?? [:] {
            let before = byHash[hash]
            fields[hash, default: [:]].merge(new) { $1 }
            changed.insert(hash)
            let name = text(fields[hash]?["name"])
            if before == nil, !known.isEmpty || !isFull {
                events.append(EngineEvent(kind: .added, level: .normal, hash: hash, message: name, date: .now))
            }
            if let before, before.state.isDownloading, before.progress < 1, number(fields[hash]?["amount_left"]) == 0, state(of: hash).isSeeding || state(of: hash) == .pausedUpload {
                events.append(EngineEvent(kind: .finished, level: .normal, hash: hash, message: name, date: .now))
            }
        }
        for hash in answer["torrents_removed"] as? [String] ?? [] { fields[hash] = nil }
        for hash in byHash.keys where fields[hash] == nil {
            if let id = byHash[hash]?.id { hashes[id] = nil }
            byHash[hash] = nil
            details[hash] = nil
        }
        order = order.filter { fields[$0] != nil } + fields.keys.filter { byHash[$0] == nil }.sorted { number(fields[$0]?["added_on"]) < number(fields[$1]?["added_on"]) }
        for hash in changed where fields[hash] != nil { rebuild(hash) }
        publish()

        stats = SessionStats(dhtNodes: Int(number(serverState["dht_nodes"])),
                             downloadSpeed: number(serverState["dl_info_speed"]), downloadSession: number(serverState["dl_info_data"]),
                             uploadSpeed: number(serverState["up_info_speed"]), uploadSession: number(serverState["up_info_data"]),
                             connection: ["connected": .online, "firewalled": .firewalled][text(serverState["connection_status"])] ?? .offline,
                             allTimeDownload: number(serverState["alltime_dl"]), allTimeUpload: number(serverState["alltime_ul"]),
                             counters: ["net.recv_failed_bytes": number(serverState["total_wasted_session"]),
                                        "peer.num_peers_connected": number(serverState["total_peer_connections"]),
                                        "disk.queued_write_bytes": number(serverState["total_queued_size"]),
                                        "disk.queued_disk_jobs": number(serverState["queued_io_jobs"])],
                             downloadLimit: number(serverState["dl_rate_limit"]), uploadLimit: number(serverState["up_rate_limit"]))
        // What happened while the window showed another server isn't news.
        if !events.isEmpty, !isFromMemory { onEvents?(events) }
        isFromMemory = false
    }

    private func publish() { torrents = order.compactMap { byHash[$0] } }

    private func state(of hash: String) -> TorrentState {
        switch text(fields[hash]?["state"]) {
        case "downloading", "forcedDL": .downloading
        case "metaDL", "forcedMetaDL": .downloadingMetadata
        case "stalledDL": .stalledDownloading
        case "stoppedDL", "pausedDL": .pausedDownload
        case "queuedDL": .queuedDownload
        case "uploading", "forcedUP": .uploading
        case "stalledUP": .stalledUploading
        case "stoppedUP", "pausedUP": .pausedUpload
        case "queuedUP": .queuedUpload
        case "checkingDL", "checkingUP", "checkingResumeData", "allocating", "queuedForChecking": .checking
        case "moving": .moving
        default: .error
        }
    }

    private func rebuild(_ hash: String) {
        guard let raw = fields[hash] else { return }
        var t = byHash[hash] ?? Torrent(name: "", size: 0, progress: 0, state: .checking, seedsConnected: 0, seedsTotal: 0, peersConnected: 0, peersTotal: 0,
                                        downloadSpeed: 0, uploadSpeed: 0, eta: nil, ratio: 0, category: "", tags: [], addedOn: .now, completedOn: nil,
                                        savePath: "", files: [], trackers: [], peers: [], downloaded: 0, uploaded: 0)
        let details = details[hash], more = details?.properties ?? [:]
        // Newer versions tell more in the list; older ones only when asked about one torrent.
        func value(_ key: String, _ other: String? = nil) -> Any? { raw[key] ?? more[other ?? key] }
        func limit(_ key: String) -> Int? { let value = number(raw[key] ?? -2); return value == -2 ? nil : Int(value) }

        t.hash = hash
        t.name = text(raw["name"])
        t.state = state(of: hash)
        t.size = number(raw["total_size"])
        t.sizeWanted = number(raw["size"])
        t.progress = (raw["progress"] as? NSNumber)?.doubleValue ?? 0
        t.seedsConnected = Int(number(raw["num_seeds"]))
        t.seedsTotal = max(0, Int(number(raw["num_complete"])))
        t.peersConnected = Int(number(raw["num_leechs"]))
        t.peersTotal = max(0, Int(number(raw["num_incomplete"])))
        t.downloadSpeed = number(raw["dlspeed"])
        t.uploadSpeed = number(raw["upspeed"])
        let eta = Int(number(raw["eta"]))
        t.eta = eta >= 8_640_000 || t.progress >= 1 ? nil : eta
        t.ratio = max(0, (raw["ratio"] as? NSNumber)?.doubleValue ?? 0)
        t.availability = max(0, (raw["availability"] as? NSNumber)?.doubleValue ?? 0)
        t.category = text(raw["category"])
        t.tags = text(raw["tags"]).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        t.addedOn = date(raw["added_on"]) ?? .distantPast
        t.completedOn = date(raw["completion_on"])
        t.downloaded = number(raw["downloaded"])
        t.uploaded = number(raw["uploaded"])
        t.sessionDownloaded = number(raw["downloaded_session"])
        t.sessionUploaded = number(raw["uploaded_session"])
        t.downloadLimit = max(0, number(raw["dl_limit"]))
        t.uploadLimit = max(0, number(raw["up_limit"]))
        t.seedingTime = Int(number(value("seeding_time")))
        t.activeTime = Int(number(value("time_active", "time_elapsed")))
        t.queuePosition = Int(number(raw["priority"])) - 1
        t.ratioLimit = (raw["ratio_limit"] as? NSNumber).flatMap { $0.doubleValue == -2 ? nil : $0.doubleValue }
        t.seedTimeLimit = limit("seeding_time_limit")
        t.inactiveSeedTimeLimit = limit("inactive_seeding_time_limit")
        t.limitAction = Self.limitActions.first { $0.value == text(raw["share_limit_action"]) }?.key
        t.sequential = raw["seq_dl"] as? Bool ?? false
        t.firstLastPiece = raw["f_l_piece_prio"] as? Bool ?? false
        t.superSeeding = raw["super_seeding"] as? Bool ?? false
        t.isForced = raw["force_start"] as? Bool ?? false
        t.isAutoManaged = raw["auto_tmm"] as? Bool ?? false
        let isPrivate = value("private", "is_private") as? Bool
        t.isPrivate = isPrivate ?? false
        t.knowsPrivacy = isPrivate != nil
        t.infoHashV1 = text(value("infohash_v1"))
        t.infoHashV2 = text(value("infohash_v2"))
        if t.infoHashV1.isEmpty, t.infoHashV2.isEmpty { t.infoHashV1 = hash }   // before 4.4 there was only one
        t.comment = text(value("comment"))
        t.createdBy = text(value("created_by"))
        t.creationDate = date(value("creation_date"))
        t.pieceCount = max(0, Int(number(value("pieces_num"))))
        t.pieceLength = max(0, number(value("piece_size")))
        t.piecesHave = max(0, Int(number(value("pieces_have"))))
        t.wasted = max(0, number(value("total_wasted")))
        t.connectionsCurrent = Int(number(value("connections_count", "nb_connections")))
        t.connectionsLimit = max(0, Int(number(value("connections_limit", "nb_connections_limit"))))
        t.nextAnnounce = max(0, Int(number(value("reannounce"))))
        t.lastSeenComplete = date(raw["seen_complete"])
        t.lastActivity = date(raw["last_activity"])
        t.idleSeconds = t.lastActivity.map { max(0, Int(-$0.timeIntervalSinceNow)) }
        t.currentTracker = text(raw["tracker"])
        t.hasMetadata = value("has_metadata") as? Bool ?? (t.state != .downloadingMetadata && t.size > 0)
        t.errorText = switch text(raw["state"]) {
        case "missingFiles": "The files are missing on the server."
        case "error": "The server reports an error with this torrent. Its log says more."
        default: ""
        }

        // While it is incomplete it can be in another folder.
        let folder = text(raw["save_path"]), incomplete = text(raw["download_path"])
        let isElsewhere = !incomplete.isEmpty && t.progress < 1 && incomplete != folder
        t.savePath = isElsewhere ? incomplete : folder
        t.finishPath = isElsewhere ? folder : nil
        t.serverContentPath = text(raw["content_path"])

        let addresses = trackersByHash[hash] ?? (t.currentTracker.isEmpty ? [] : [t.currentTracker])
        let hasError = raw["has_tracker_error"] as? Bool == true || raw["has_other_announce_error"] as? Bool == true
        t.trackers = details?.trackers ?? addresses.map {
            TrackerInfo(tier: "", url: $0, status: hasError ? .notWorking : $0 == t.currentTracker ? .working : .notContacted, message: "")
        }
        t.peers = details?.peers ?? []
        t.webSeeds = details?.webSeeds ?? []
        t.files = details?.tree.roots ?? []
        t.fileCount = details?.files.count ?? 0
        t.pieceMap = details?.pieces ?? PieceMap()

        byHash[hash] = t
        hashes[t.id] = hash
    }

    private static let limitActions: [ShareLimitAction: String] = [.stop: "Stop", .remove: "Remove", .removeWithFiles: "RemoveWithContent", .superSeed: "EnableSuperSeeding"]

    @MainActor
    private func loadDetails(_ hash: String) async throws {
        let query = ["hash": hash]
        async let properties = client.object("torrents/properties", query)
        async let trackers = client.array("torrents/trackers", query)
        async let files = client.array("torrents/files", query)
        async let peers = client.object("sync/torrentPeers", ["hash": hash, "rid": "0"])
        async let webSeeds = client.array("torrents/webseeds", query)
        async let states = client.array("torrents/pieceStates", query)
        async let availability = supports(2, 15, 1) ? client.array("torrents/pieceAvailability", query) : []

        var new = details[hash] ?? Details()
        /// The first time, each part shows when it is there. Later they all change in one step.
        let isFirst = details[hash] == nil
        func show(_ part: Details) {
            guard byHash[hash] != nil, !Task.isCancelled else { return }
            details[hash] = part
            // Only the torrent on screen keeps its details; the rest would get old.
            details = details.filter { $0.key == hash || $0.key == focus }
            rebuild(hash)
            publish()
        }
        new.files = try await files.compactMap { $0 as? [String: Any] }.enumerated().map { position, file in
            FileTree.Entry(index: file["index"] == nil ? position : Int(number(file["index"])),
                           path: text(file["name"]).replacingOccurrences(of: "\\", with: "/"), size: number(file["size"]),
                           progress: (file["progress"] as? NSNumber)?.doubleValue ?? 0,
                           priority: Self.priority(Int(number(file["priority"]))),
                           availability: max(0, (file["availability"] as? NSNumber)?.doubleValue ?? 0))
        }
        new.tree.update(new.files)
        if isFirst { show(new); onChange?() }
        new.properties = try await properties
        if isFirst { show(new); onChange?() }
        new.trackers = try await trackers.compactMap { $0 as? [String: Any] }.map(tracker)
        new.peers = (try await peers["peers"] as? [String: [String: Any]] ?? [:]).sorted { $0.key < $1.key }.map { peer($0.key, $0.value) }
        // Spaces come decoded, but the server only takes the address back when it is encoded.
        new.webSeeds = try await webSeeds.compactMap { ($0 as? [String: Any])?["url"] as? String }
            .map { $0.addingPercentEncoding(withAllowedCharacters: Self.addressCharacters) ?? $0 }
        // Here 1 means "being downloaded" and 2 "there"; in PieceMap it is the other way round.
        let pieces = Data(try await states.map { [0, 2, 1, 0][min(max(Int(number($0)), 0), 3)] })
        new.pieces = PieceMap(states: pieces, peers: Data(try await availability.map { UInt8(clamping: number($0)) }))
        show(new)
    }

    private func tracker(_ raw: [String: Any]) -> TrackerInfo {
        func count(_ key: String) -> Int? { let value = Int(number(raw[key] ?? -1)); return value < 0 ? nil : value }
        let tier = raw["tier"].map { Int(number($0)) } ?? -1, url = text(raw["url"])
        let status: TrackerInfo.Status = switch number(raw["status"]) {
        case 0: .disabled
        case 2: .working
        case 3: .updating
        case 4...6: .notWorking
        default: .notContacted
        }
        return TrackerInfo(tier: url.hasPrefix("** [") || tier < 0 ? "" : String(tier), url: url, status: status,
                           seeds: count("num_seeds"), leeches: count("num_leeches"), downloaded: count("num_downloaded"), message: text(raw["msg"]))
    }

    private func peer(_ address: String, _ raw: [String: Any]) -> Peer {
        Peer(ip: text(raw["ip"]).isEmpty ? address : text(raw["ip"]), port: Int(number(raw["port"])), countryFlag: CountryDatabase.flag(text(raw["country_code"])),
             connection: text(raw["connection"]), flags: text(raw["flags"]), client: text(raw["client"]),
             progress: (raw["progress"] as? NSNumber)?.doubleValue ?? 0, downSpeed: number(raw["dl_speed"]), upSpeed: number(raw["up_speed"]),
             downloaded: number(raw["downloaded"]), uploaded: number(raw["uploaded"]))
    }

    private static func priority(_ value: Int) -> FilePriority {
        switch value {
        case 0: .skip
        case 7: .maximal
        case 6: .high
        default: .normal
        }
    }

    private static func value(_ priority: FilePriority) -> String {
        switch priority {
        case .skip: "0"
        case .normal: "1"
        case .high: "6"
        case .maximal: "7"
        }
    }

    func setDetailFocus(_ id: Torrent.ID?) {
        let hash = id.flatMap { hashes[$0] }
        guard hash != focus else { return }
        focus = hash
    }

    func loadDetails(_ id: Torrent.ID, completion: @escaping () -> Void) {
        guard let hash = hashes[id] else { return completion() }
        detailsTask?.cancel()
        detailsTask = Task { @MainActor in
            try? await loadDetails(hash)
            onChange?()
            completion()
        }
    }

    // MARK: - Sending commands

    /// Commands go out one after the other. The same one for many torrents becomes one request.
    private func send(_ path: String, _ ids: [Torrent.ID], _ fields: [String: String] = [:]) {
        let hashes = ids.compactMap { self.hashes[$0] }
        guard !hashes.isEmpty else { return }
        if let last = commands.indices.last, commands[last].path == path, commands[last].fields == fields, commands[last].work == nil, !commands[last].hashes.isEmpty {
            commands[last].hashes += hashes.filter { !commands[last].hashes.contains($0) }
        } else {
            commands.append(Command(path: path, fields: fields, hashes: hashes))
        }
        work()
    }

    /// The commands that name one torrent, or none.
    private func send(_ path: String, _ fields: [String: String]) {
        commands.append(Command(path: path, fields: fields))
        work()
    }

    private func send(_ id: Torrent.ID, _ path: String, _ fields: [String: String]) {
        if let hash = hashes[id] { send(path, fields.merging(["hash": hash]) { $1 }) }
    }

    private func perform(_ body: @escaping () async throws -> Void) {
        commands.append(Command(path: "", fields: [:], work: body))
        work()
    }

    /// Connects, then sends the commands that couldn't be sent before.
    @MainActor
    func sendAgain() {
        resending += unsent
        unsent = []
        if status != .connected { reconnect() }
        Task { @MainActor [weak self] in
            for _ in 0..<40 where self?.status == .connecting { try? await Task.sleep(for: .milliseconds(250)) }
            self?.resend()
        }
    }

    private func resend() {
        guard !resending.isEmpty else { return }
        commands = resending + commands
        resending = []
        work()
    }

    private func work() {
        guard worker == nil else { return }
        worker = Task { @MainActor [weak self] in
            var failure: String?, unsent: [Command] = []
            while let self, !Task.isCancelled {
                self.queueLimits()
                guard !self.commands.isEmpty else { break }
                let command = self.commands.removeFirst()
                do {
                    // The torrents of an earlier connection can be clicked before the new one is there.
                    while self.status == .connecting, self.loop?.isCancelled == false { try await Task.sleep(for: .milliseconds(50)) }
                    guard self.status == .connected else {
                        unsent.append(command)
                        throw RemoteError.unreachable("There is no connection to the server at the moment.")
                    }
                    do {
                        try await self.run(command)
                    } catch RemoteError.needsSignIn {
                        try await self.client.signIn()
                        try await self.run(command)
                    }
                } catch is CancellationError {
                    return
                } catch {
                    failure = failure ?? error.localizedDescription
                }
            }
            guard let self, !Task.isCancelled else { return }
            self.worker = nil
            if let failure {
                self.needsEverything = true   // also when an answer is on its way right now
                self.unsent = unsent
                self.onFailure?(failure, unsent.isEmpty)
            }
            self.refreshSoon()
        }
    }

    private func run(_ command: Command) async throws {
        if let work = command.work { return try await work() }
        var fields = command.fields
        if !command.hashes.isEmpty { fields["hashes"] = command.hashes.joined(separator: "|") }
        _ = try await client.post(command.path, fields)
    }

    /// Changes a field here too: a second change right after it starts from the new value, and
    /// the server doesn't report some changes (share limits) until something else happens.
    private func set(_ id: Torrent.ID, _ key: String, _ value: Any) {
        guard let hash = hashes[id] else { return }
        fields[hash]?[key] = value
        rebuild(hash)
    }

    private func isOn(_ id: Torrent.ID, _ key: String) -> Bool { hashes[id].flatMap { fields[$0]?[key] as? Bool } ?? false }

    // MARK: - Torrents

    func resume(_ id: Torrent.ID) { send(supports(2, 11) ? "torrents/start" : "torrents/resume", [id]) }
    func pause(_ id: Torrent.ID) { send(supports(2, 11) ? "torrents/stop" : "torrents/pause", [id]) }
    func forceStart(_ id: Torrent.ID) { send("torrents/setForceStart", [id], ["value": "true"]) }
    // A server has no Trash for us: its files stay or are gone.
    func remove(_ id: Torrent.ID, files: RemovedFiles) { send("torrents/delete", [id], ["deleteFiles": String(files != .keep)]) }
    func forceRecheck(_ id: Torrent.ID) { send("torrents/recheck", [id]) }
    func forceReannounce(_ id: Torrent.ID) { send("torrents/reannounce", [id]) }
    func setLocation(_ id: Torrent.ID, path: String) { send("torrents/setLocation", [id], ["location": path]) }
    func renameTorrent(_ id: Torrent.ID, name: String) { send(id, "torrents/rename", ["name": name]) }
    func setCategory(_ id: Torrent.ID, category: String) { send("torrents/setCategory", [id], ["category": category]) }
    func setAutoManaged(_ id: Torrent.ID, enabled: Bool) { send("torrents/setAutoManagement", [id], ["enable": String(enabled)]) }
    func setSuperSeeding(_ id: Torrent.ID, enabled: Bool) { send("torrents/setSuperSeeding", [id], ["value": String(enabled)]) }
    func setDownloadLimit(_ id: Torrent.ID, bytesPerSecond: Int) { send("torrents/setDownloadLimit", [id], ["limit": String(bytesPerSecond)]) }
    func setUploadLimit(_ id: Torrent.ID, bytesPerSecond: Int) { send("torrents/setUploadLimit", [id], ["limit": String(bytesPerSecond)]) }
    func setComment(_ id: Torrent.ID, _ comment: String) { send("torrents/setComment", [id], ["comment": comment]) }
    func magnetLink(for id: Torrent.ID) -> String? { hashes[id].flatMap { fields[$0]?["magnet_uri"] as? String } }

    // The server can only switch these two over, so ask only when that is what's needed.
    func setSequential(_ id: Torrent.ID, enabled: Bool) {
        guard isOn(id, "seq_dl") != enabled else { return }
        set(id, "seq_dl", enabled)
        send("torrents/toggleSequentialDownload", [id])
    }

    func setFirstLastPiece(_ id: Torrent.ID, enabled: Bool) {
        guard isOn(id, "f_l_piece_prio") != enabled else { return }
        set(id, "f_l_piece_prio", enabled)
        send("torrents/toggleFirstLastPiecePrio", [id])
    }

    func queueMove(_ id: Torrent.ID, _ move: QueueMove) {
        let command = switch move { case .top: "topPrio"; case .up: "increasePrio"; case .down: "decreasePrio"; case .bottom: "bottomPrio" }
        send("torrents/" + command, [id])
    }

    // The server takes all four limits together, so they wait until the last one is known.
    func setRatioLimit(_ id: Torrent.ID, ratio: Double?) { setLimit(id, "ratio_limit", ratio ?? -2) }
    func setSeedTimeLimit(_ id: Torrent.ID, minutes: Int?) { setLimit(id, "seeding_time_limit", minutes ?? -2) }
    func setInactiveSeedTimeLimit(_ id: Torrent.ID, minutes: Int?) { setLimit(id, "inactive_seeding_time_limit", minutes ?? -2) }
    func setLimitAction(_ id: Torrent.ID, _ action: ShareLimitAction?) { setLimit(id, "share_limit_action", action.flatMap { Self.limitActions[$0] } ?? "Default") }

    private func setLimit(_ id: Torrent.ID, _ key: String, _ value: Any) {
        guard let hash = hashes[id] else { return }
        set(id, key, value)
        limitsToSend.insert(hash)
        work()
    }

    private func queueLimits() {
        for hash in limitsToSend.sorted() {
            guard let raw = fields[hash], let id = byHash[hash]?.id else { continue }
            var limits = ["ratioLimit": "\(raw["ratio_limit"] ?? -2)", "seedingTimeLimit": "\(raw["seeding_time_limit"] ?? -2)",
                          "inactiveSeedingTimeLimit": "\(raw["inactive_seeding_time_limit"] ?? -2)"]
            if supports(2, 12) { limits["shareLimitAction"] = text(raw["share_limit_action"]) }
            send("torrents/setShareLimits", [id], limits)
        }
        limitsToSend = []
    }

    func exportTorrent(_ id: Torrent.ID, to path: String, completion: @escaping (Bool) -> Void) {
        guard let hash = hashes[id] else { return completion(false) }
        Task { @MainActor in
            do {
                try await client.get("torrents/export", ["hash": hash]).write(to: URL(fileURLWithPath: path))
                completion(true)
            } catch {
                completion(false)
            }
        }
    }

    // MARK: - Categories and tags

    var usesSubcategories: Bool { supports(2, 15) || serverState["use_subcategories"] as? Bool == true }
    func allCategoryNames() -> [String] { Array(categories.keys) }
    func categoryPath(_ name: String) -> String? { categories[name].flatMap { $0.isEmpty ? nil : $0 } }
    func createCategory(_ name: String) { if categories[name] == nil { send("torrents/createCategory", ["category": name, "savePath": ""]) } }
    func deleteCategory(_ name: String) { send("torrents/removeCategories", ["categories": name]) }
    func setCategoryPath(_ name: String, path: String) { send("torrents/editCategory", ["category": name, "savePath": path]) }

    func allTagNames() -> [String] { Array(tags) }
    func createTag(_ name: String) { send("torrents/createTags", ["tags": name]) }
    func deleteTag(_ name: String) { send("torrents/deleteTags", ["tags": name]) }

    func setTags(_ id: Torrent.ID, tags: [String]) {
        guard let hash = hashes[id] else { return }
        let now = Set(byHash[hash]?.tags ?? []), wanted = Set(tags)
        for tag in wanted.subtracting(now).sorted() { send("torrents/addTags", [id], ["tags": tag]) }
        for tag in now.subtracting(wanted).sorted() { send("torrents/removeTags", [id], ["tags": tag]) }
        byHash[hash]?.tags = tags
        // The next change starts from what the list has. For many torrents at once, the list is made once.
        guard !isPublishing else { return }
        isPublishing = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            isPublishing = false
            publish()
            onChange?()
        }
    }

    // MARK: - Files

    func files(_ id: Torrent.ID) -> [EngineFile] {
        (hashes[id].flatMap { details[$0] }?.files ?? []).map { EngineFile(index: $0.index, path: $0.path, size: $0.size, progress: $0.progress, priority: $0.priority) }
    }

    private func tree(_ id: Torrent.ID) -> FileTree? { hashes[id].flatMap { details[$0] }?.tree }

    func toggleFileSelection(torrentID: Torrent.ID, fileID: TorrentFile.ID) {
        guard let file = tree(torrentID)?.file(fileID) else { return }
        setFilePriority(torrentID: torrentID, fileID: fileID, priority: file.isSelected ? .skip : .normal)
    }

    func setAllFiles(torrentID: Torrent.ID, selected: Bool) {
        setFilePriorities(torrentID, indices: files(torrentID).map(\.index), priority: selected ? .normal : .skip)
    }

    func setFilePriority(torrentID: Torrent.ID, fileID: TorrentFile.ID, priority: FilePriority) {
        setFilePriorities(torrentID, indices: tree(torrentID)?.indices(of: fileID) ?? [], priority: priority)
    }

    /// One request for all of them.
    func setFilePriority(torrentID: Torrent.ID, fileIDs: [TorrentFile.ID], priority: FilePriority) {
        guard let tree = tree(torrentID) else { return }
        setFilePriorities(torrentID, indices: Set(fileIDs.flatMap(tree.indices)).sorted(), priority: priority)
    }

    func setFilePriorities(_ id: Torrent.ID, indices: [Int], priority: FilePriority) {
        guard !indices.isEmpty else { return }
        send(id, "torrents/filePrio", ["id": indices.map(String.init).joined(separator: "|"), "priority": Self.value(priority)])
    }

    func renameFile(torrentID: Torrent.ID, fileID: TorrentFile.ID, newName: String) {
        guard let file = tree(torrentID)?.file(fileID), !newName.isEmpty, !newName.split(separator: "/").contains("..") else { return }
        let parent = (file.relativePath as NSString).deletingLastPathComponent
        send(torrentID, file.isDirectory ? "torrents/renameFolder" : "torrents/renameFile",
             ["oldPath": file.relativePath, "newPath": parent.isEmpty ? newName : parent + "/" + newName])
    }

    func renameFile(_ id: Torrent.ID, index: Int, path: String) {
        guard let old = files(id).first(where: { $0.index == index })?.path else { return }
        send(id, "torrents/renameFile", ["oldPath": old, "newPath": path])
    }

    // MARK: - Trackers and peers

    func mergeTrackers(_ id: Torrent.ID, trackers: [String]) {
        guard let hash = hashes[id] else { return }
        let new = trackers.filter { address in !(trackersByHash[hash] ?? []).contains(address) }
        if !new.isEmpty { send(id, "torrents/addTrackers", ["urls": new.joined(separator: "\n")]) }
    }

    func removeTrackers(_ id: Torrent.ID, urls: [String]) { send(id, "torrents/removeTrackers", ["urls": list(urls)]) }

    func setTrackers(_ id: Torrent.ID, _ trackers: [TrackerEdit]) {
        let now = (hashes[id].flatMap { byHash[$0] }?.trackers ?? []).filter { !$0.isPeerSource }.map { TrackerEdit(url: $0.url, tier: Int($0.tier) ?? 0) }
        let gone = now.filter { !trackers.contains($0) }, new = trackers.filter { !now.contains($0) }
        if gone.count == 1, new.count == 1, gone[0].url != new[0].url, gone[0].tier == new[0].tier {
            send(id, "torrents/editTracker", [supports(2, 13) ? "url" : "origUrl": gone[0].url, "newUrl": new[0].url])
            return
        }
        if !gone.isEmpty { removeTrackers(id, urls: gone.map(\.url)) }
        // An empty line starts the next tier.
        let lines = (0...(new.map(\.tier).max() ?? 0)).flatMap { tier in (tier > 0 ? [""] : []) + new.filter { $0.tier == tier }.map(\.url) }
        if !new.isEmpty { send(id, "torrents/addTrackers", ["urls": lines.joined(separator: "\n")]) }
    }

    func reannounce(_ id: Torrent.ID, trackers: [String]) {
        send("torrents/reannounce", [id], supports(2, 11, 10) ? ["trackers": list(trackers)] : [:])
    }

    func addWebSeeds(_ id: Torrent.ID, urls: [String]) { send(id, "torrents/addWebSeeds", ["urls": list(urls)]) }
    func removeWebSeeds(_ id: Torrent.ID, urls: [String]) { send(id, "torrents/removeWebSeeds", ["urls": list(urls)]) }

    func addPeers(_ id: Torrent.ID, addresses: [String]) -> Int {
        send("torrents/addPeers", [id], ["peers": addresses.joined(separator: "|")])
        return addresses.count
    }

    func banPeers(_ addresses: [String]) { send("transfer/banPeers", ["peers": addresses.joined(separator: "|")]) }

    private static let addressCharacters = CharacterSet(charactersIn: "\u{21}"..."\u{7E}")

    /// Addresses in one field, with | between them. The server decodes each one again.
    private func list(_ urls: [String]) -> String {
        guard supports(2, 11, 3) else { return urls.joined(separator: "|") }
        return urls.map { $0.addingPercentEncoding(withAllowedCharacters: Self.addressCharacters.subtracting(.init(charactersIn: "|%"))) ?? $0 }
            .joined(separator: "|")
    }

    // MARK: - The whole server

    var usesAlternativeLimits: Bool { serverState["use_alt_speed_limits"] as? Bool ?? false }
    var freeSpace: Int64? { serverState["free_space_on_disk"].map(number) }
    var defaultSavePath: String { text(preferences["save_path"]) }
    /// Whether the server can look up the files of a magnet link before it is added.
    var fetchesMetadata: Bool { supports(2, 11, 9) }

    func setAlternativeLimits(_ on: Bool) {
        guard on != usesAlternativeLimits else { return }
        serverState["use_alt_speed_limits"] = on
        send("transfer/toggleSpeedLimitsMode", [:])
    }

    /// Changes the limits in use: the alternative ones while those are on.
    func setSpeedLimit(download: Bool, bytesPerSecond: Int64) {
        send(download ? "transfer/setDownloadLimit" : "transfer/setUploadLimit", ["limit": String(bytesPerSecond)])
    }

    // MARK: - Adding

    /// What the server does with a new torrent when nothing else is said.
    var addDefaults: AddOptions {
        func on(_ key: String) -> Bool { preferences[key] as? Bool ?? false }
        var options = AddOptions(startStopped: on("add_stopped_enabled") || on("start_paused_enabled"), topOfQueue: on("add_to_top_of_queue"))
        options.isAutoManaged = on("auto_tmm_enabled")
        options.contentLayout = Self.layouts.first { $0.value == text(preferences["torrent_content_layout"]) }?.key ?? .original
        options.stopCondition = Self.stopConditions.first { $0.value == text(preferences["torrent_stop_condition"]) }?.key ?? .none
        options.incompletePath = on("temp_path_enabled") ? text(preferences["temp_path"]) : nil
        return options
    }

    private static let layouts: [TorrentContentLayout: String] = [.original: "Original", .subfolder: "Subfolder", .noSubfolder: "NoSubfolder"]
    private static let stopConditions: [StopCondition: String] = [.none: "None", .metadataReceived: "MetadataReceived", .filesChecked: "FilesChecked"]

    func addMagnet(_ uri: String) { addTorrent(uri, isFile: false, options: addDefaults) }

    func addTorrent(_ source: String, isFile: Bool, options: AddOptions) {
        let name = isFile ? (source as NSString).lastPathComponent : ""
        // Read now: the file may be in a temporary folder.
        let data = isFile ? FileManager.default.contents(atPath: source) : nil
        let inspection = inspect(source, isFile: isFile)
        // The server doesn't count the filler between the files.
        let priorities = zip(options.filePriorities, inspection?.files ?? []).filter { !$1.isPadding }.map { $0.0 == 0 ? 0 : 1 }
        let isPartial = priorities.contains(0)

        var form = ["stopped": String(options.startStopped), "paused": String(options.startStopped), "autoTMM": String(options.isAutoManaged),
                    "sequentialDownload": String(options.sequential), "firstLastPiecePrio": String(options.firstLastPiece),
                    "skip_checking": String(options.skipHashCheck), "addToTopOfQueue": String(options.topOfQueue),
                    "contentLayout": Self.layouts[options.contentLayout]!, "stopCondition": Self.stopConditions[options.stopCondition]!,
                    "category": options.category, "tags": options.tags.joined(separator: ",")]
        if !options.isAutoManaged, let path = options.savePath, !path.isEmpty { form["savepath"] = path }
        if !options.isAutoManaged, let path = options.incompletePath {
            form["useDownloadPath"] = String(!path.isEmpty)
            if !path.isEmpty { form["downloadPath"] = path }
        }
        if !options.name.isEmpty { form["rename"] = options.name }
        if options.downloadLimit > 0 { form["dlLimit"] = String(options.downloadLimit) }
        if options.uploadLimit > 0 { form["upLimit"] = String(options.uploadLimit) }
        if let ratio = options.ratioLimit { form["ratioLimit"] = String(ratio) }
        if let minutes = options.seedTimeLimit { form["seedingTimeLimit"] = String(minutes) }
        if let minutes = options.inactiveSeedTimeLimit { form["inactiveSeedingTimeLimit"] = String(minutes) }
        if !isFile { form["urls"] = source }

        perform { [self] in
            let answer: Data
            var form = form, file = data.map { (name: name, data: $0) }
            if isPartial, let uploaded = file, let hash = await sendAhead(uploaded) {
                // The choice of files is only taken for a torrent the server knows already.
                form["urls"] = hash
                form["filePriorities"] = priorities.map(String.init).joined(separator: ",")
                file = nil
            }
            do {
                answer = try await client.upload("torrents/add", fields: form, file: file)
            } catch let error as RemoteError where error.isRefusal {
                if case .refused(let status, let message) = error, status != 409, !message.isEmpty { throw error }
                throw RemoteError.refused(0, "The server couldn\u{2019}t add \u{201C}\(inspection?.name ?? name)\u{201D}. It may have it already.")
            }
            if String(decoding: answer, as: UTF8.self) == "Fails." {
                throw RemoteError.refused(0, "The server couldn\u{2019}t add \u{201C}\(inspection?.name ?? name)\u{201D}.")
            }
            // Older versions can only be told once the torrent is there.
            if isPartial, form["filePriorities"] == nil, let hash = inspection?.infoHash {
                let skipped = priorities.indices.filter { priorities[$0] == 0 }.map(String.init).joined(separator: "|")
                for attempt in 1...10 {
                    try await Task.sleep(for: .milliseconds(300))
                    do {
                        _ = try await client.post("torrents/filePrio", ["hash": hash, "id": skipped, "priority": "0"])
                        break
                    } catch let error as RemoteError where error.isRefusal && attempt < 10 {}
                }
            }
        }
    }

    /// Gives the server a torrent file to read without adding it. Its hash, nil when the server
    /// is too old for that.
    private func sendAhead(_ file: (name: String, data: Data)) async -> String? {
        guard fetchesMetadata, let answer = try? await client.upload("torrents/parseMetadata", fields: [:], file: file),
              let found = try? JSONSerialization.jsonObject(with: answer) else { return nil }
        // A list since 5.2, before that a table with the file names.
        let first = (found as? [[String: Any]])?.first ?? (found as? [String: [String: Any]])?.values.first
        return first?["hash"] as? String
    }

    func inspect(_ source: String, isFile: Bool) -> AddInspection? {
        guard var found = parser.inspect(source, isFile: isFile) else { return nil }
        // The parser knows its own list, not this one. A torrent with both kinds of hash goes by
        // the second one, cut short.
        let names = [found.infoHash, found.infoHashV1, String(found.infoHashV2.prefix(40))].map { $0.lowercased() }.filter { !$0.isEmpty }
        found.existingID = byHash.values.first { torrent in
            names.contains(torrent.hash) || names.contains(torrent.infoHashV1) || (!torrent.infoHashV2.isEmpty && names.contains(String(torrent.infoHashV2.prefix(40))))
        }?.id
        return found
    }

    /// The server looks for the file list, not this Mac: the person may not want to show this
    /// Mac's address to the peers.
    func startMetadataFetch(_ magnet: String) {
        guard fetchesMetadata, let hash = inspect(magnet, isFile: false)?.infoHash, metadataFiles[hash] == nil else { return }
        metadataTasks[hash]?.cancel()
        metadataTasks[hash] = Task { @MainActor [weak self] in
            while !Task.isCancelled, let self {
                if let answer = try? await self.client.post("torrents/fetchMetadata", ["source": magnet]),
                   let found = try? JSONSerialization.jsonObject(with: answer) as? [String: Any], found["info"] != nil,
                   let data = try? await self.client.post("torrents/saveMetadata", ["source": magnet]) {
                    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                    let file = folder.appendingPathComponent(hash).appendingPathExtension("torrent")
                    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    if (try? data.write(to: file)) != nil { self.metadataFiles[hash] = file.path }
                    return
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func metadataFile(for infoHash: String) -> String? { metadataFiles[infoHash] }
    func cancelMetadataFetch(_ infoHash: String) { metadataTasks.removeValue(forKey: infoHash)?.cancel() }
}
