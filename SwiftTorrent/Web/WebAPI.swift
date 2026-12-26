import Foundation

/// The commands of qBittorrent's Web API, version 2, so that its phone apps and programs like
/// Sonarr work with this app too. Left out on purpose: anything that would let a web client run
/// programs on this Mac or change how it signs in.
@MainActor
final class WebAPI {
    private unowned let model: AppModel
    private var responseID = 0
    private var engine: TorrentEngine { model.engine }

    init(model: AppModel) { self.model = model }

    private struct Failure: Error { var status: Int; var text = "" }

    private static let reads: Set<String> = [
        "app/version", "app/webapiVersion", "app/buildInfo", "app/preferences", "app/defaultSavePath", "log/main", "log/peers",
        "sync/maindata", "sync/torrentPeers", "transfer/info", "transfer/speedLimitsMode", "transfer/downloadLimit", "transfer/uploadLimit",
        "torrents/info", "torrents/count", "torrents/properties", "torrents/trackers", "torrents/webseeds", "torrents/files", "torrents/pieceStates",
        "torrents/downloadLimit", "torrents/uploadLimit", "torrents/categories", "torrents/tags", "torrents/export",
        "rss/items", "rss/rules", "rss/matchingArticles", "search/status", "search/results", "search/plugins"]

    static func changes(_ name: String) -> Bool { !reads.contains(name) }

    func answer(_ name: String, _ request: HTTPRequest) async -> HTTPResponse {
        do {
            let group = name.split(separator: "/").first ?? ""
            let fields = request.fields
            return switch group {
            case "app": try app(name, fields)
            case "log": log(name, fields)
            case "sync": try sync(name, fields)
            case "transfer": try transfer(name, fields)
            case "torrents": try torrents(name, fields, request)
            case "rss": try rss(name, fields)
            case "search": try search(name, fields)
            default: throw Failure(status: 404)
            }
        } catch let failure as Failure {
            return .text(failure.text.isEmpty ? HTTPResponse.reasons[failure.status] ?? "" : failure.text, status: failure.status)
        } catch {
            return .text(error.localizedDescription, status: 500)
        }
    }

    // MARK: App

    private func app(_ name: String, _ fields: [String: String]) throws -> HTTPResponse {
        switch name {
        case "app/version": return .text("v5.1.0")   // whose API this follows
        case "app/webapiVersion": return .text("2.11.4")
        case "app/buildInfo":
            return .json(["libtorrent": LTEngineBridge.libtorrentVersion(), "bitness": 64, "platform": "macos", "qt": "", "boost": "", "openssl": "", "zlib": ""])
        case "app/defaultSavePath": return .text(TorrentSettings.downloadPath)
        case "app/preferences":
            var result = Self.preferences.reduce(into: [String: Any]()) { $0[$1.name] = $1.read() }
            result["listen_port"] = SessionSettings.port
            result["web_ui_port"] = TorrentSettings.number("webPort", 8080)
            return .json(result)
        case "app/setPreferences":
            guard let json = try? JSONSerialization.jsonObject(with: Data((fields["json"] ?? "").utf8)) as? [String: Any] else { throw Failure(status: 400) }
            for preference in Self.preferences { if let value = json[preference.name] { preference.write(value) } }
            engine.reloadSettings()
            return .text("")
        case "app/shutdown":
            Task { try? await Task.sleep(for: .milliseconds(300)); NSApplicationShutdown.quit() }
            return .text("")
        default: throw Failure(status: 404)
        }
    }

    /// qBittorrent's name for a setting, and where it is kept here.
    private struct Preference {
        var name: String
        var read: () -> Any
        var write: (Any) -> Void

        static func stored<Value>(_ name: String, _ key: String, _ fallback: Value) -> Preference {
            Preference(name: name, read: { UserDefaults.standard.object(forKey: key) as? Value ?? fallback },
                       write: { if let value = $0 as? Value { UserDefaults.standard.set(value, forKey: key) } })
        }
        /// Bytes there, KiB here.
        static func rate(_ name: String, _ key: String, _ fallback: Int) -> Preference {
            Preference(name: name, read: { TorrentSettings.number(key, fallback) * 1024 },
                       write: { if let value = $0 as? Int { UserDefaults.standard.set(max(0, value) / 1024, forKey: key) } })
        }
        static func layout(_ name: String, _ key: String, _ values: [String]) -> Preference {
            Preference(name: name, read: { values[min(max(TorrentSettings.number(key, 0), 0), values.count - 1)] },
                       write: { if let value = $0 as? String, let index = values.firstIndex(of: value) { UserDefaults.standard.set(index, forKey: key) } })
        }
    }

    private static let preferences: [Preference] = [
        Preference(name: "save_path", read: { TorrentSettings.downloadPath },
                   write: { if let path = $0 as? String, path.hasPrefix("/") { UserDefaults.standard.set(path, forKey: "downloadPath") } }),
        .stored("temp_path_enabled", "incompleteEnabled", false), .stored("temp_path", "incompletePath", ""),
        .stored("auto_tmm_enabled", "autoManaged", false), .stored("category_changed_tmm_enabled", "relocateOnCategoryChange", true),
        .stored("save_path_changed_tmm_enabled", "relocateOnPathChange", false), .stored("use_subcategories", "useSubcategories", false),
        .stored("add_stopped_enabled", "addStopped", false), .stored("add_to_top_of_queue", "addToTop", false),
        .stored("preallocate_all", "preallocate", false), .stored("incomplete_files_ext", "appendIncompleteSuffix", false),
        .layout("torrent_content_layout", "defaultContentLayout", ["Original", "Subfolder", "NoSubfolder"]),
        .layout("torrent_stop_condition", "stopCondition", ["None", "MetadataReceived", "FilesChecked"]),
        .stored("excluded_file_names_enabled", "excludedNamesEnabled", false), .stored("excluded_file_names", "excludedNames", ""),
        .rate("dl_limit", "globalDownloadKiB", 0), .rate("up_limit", "globalUploadKiB", 0),
        .rate("alt_dl_limit", "altDownloadKiB", 50), .rate("alt_up_limit", "altUploadKiB", 10),
        .stored("scheduler_enabled", "altScheduleEnabled", false), .stored("scheduler_days", "altScheduleDays", 0),
        .stored("limit_utp_rate", "rateLimitUTP", true), .stored("limit_tcp_overhead", "rateLimitOverhead", true), .stored("limit_lan_peers", "rateLimitLAN", false),
        .stored("listen_port", "listenPort", 6881), .stored("random_port", "randomPort", false), .stored("upnp", "portForwarding", true),
        .stored("max_connec", "maxConnections", 200), .stored("max_connec_per_torrent", "maxConnectionsPerTorrent", 100),
        .stored("max_uploads", "maxUploads", 4), .stored("max_uploads_per_torrent", "maxUploadsPerTorrent", 4),
        .stored("dht", "enableDHT", true), .stored("pex", "enablePeX", true), .stored("lsd", "enableLSD", true),
        .stored("encryption", "encryptionMode", 0), .stored("anonymous_mode", "anonymousMode", false),
        .stored("queueing_enabled", "queueingEnabled", true), .stored("max_active_downloads", "maxActiveDownloads", 3),
        .stored("max_active_uploads", "maxActiveUploads", 3), .stored("max_active_torrents", "maxActiveTotal", 5),
        .stored("dont_count_slow_torrents", "ignoreSlowTorrents", false), .stored("slow_torrent_dl_rate_threshold", "slowDownloadKiB", 2),
        .stored("slow_torrent_ul_rate_threshold", "slowUploadKiB", 2), .stored("slow_torrent_inactive_timer", "slowSeconds", 60),
        .stored("max_ratio_enabled", "maxRatioEnabled", false), .stored("max_ratio", "maxRatio", 2.0),
        .stored("max_seeding_time_enabled", "maxSeedingMinutesEnabled", false), .stored("max_seeding_time", "maxSeedingMinutes", 1440),
        .stored("max_inactive_seeding_time_enabled", "maxInactiveMinutesEnabled", false), .stored("max_inactive_seeding_time", "maxInactiveMinutes", 1440),
        .stored("add_trackers_enabled", "extraTrackersEnabled", false), .stored("add_trackers", "extraTrackers", ""),
        .stored("banned_IPs", "bannedPeers", ""), .stored("ip_filter_enabled", "ipFilterEnabled", false), .stored("ip_filter_trackers", "ipFilterTrackers", false),
        .stored("rss_processing_enabled", "rssEnabled", true), .stored("rss_auto_downloading_enabled", "rssAutoDownload", false),
        .stored("rss_refresh_interval", "rssRefreshMinutes", 30), .stored("rss_max_articles_per_feed", "rssMaxArticles", 50)
    ]

    private func log(_ name: String, _ fields: [String: String]) -> HTTPResponse {
        let after = Int(fields["last_known_id"] ?? "") ?? -1
        if name == "log/peers" {
            return .json(model.logStore.blockedPeers.filter { $0.id > after }.map { ["id": $0.id, "timestamp": Int($0.date.timeIntervalSince1970), "ip": $0.message, "blocked": true, "reason": "IP filter"] })
        }
        return .json(model.logStore.entries.filter { $0.id > after && fields[["normal", "info", "warning", "critical"][$0.level.rawValue]] != "false" }.map {
            ["id": $0.id, "timestamp": Int($0.date.timeIntervalSince1970), "type": 1 << $0.level.rawValue, "message": $0.message]
        })
    }

    // MARK: Lists

    private static func time(_ date: Date?) -> Int { date.map { Int($0.timeIntervalSince1970) } ?? -1 }

    private static func state(_ t: Torrent) -> String {
        switch t.state {
        case .downloadingMetadata: t.isForced ? "forcedMetaDL" : "metaDL"
        case .downloading: t.isForced ? "forcedDL" : "downloading"
        case .stalledDownloading: t.isForced ? "forcedDL" : "stalledDL"
        case .uploading: t.isForced ? "forcedUP" : "uploading"
        case .stalledUploading, .completed: t.isForced ? "forcedUP" : "stalledUP"
        case .pausedDownload: "stoppedDL"
        case .pausedUpload: "stoppedUP"
        case .queuedDownload: "queuedDL"
        case .queuedUpload: "queuedUP"
        case .checking: t.progress < 1 ? "checkingDL" : "checkingUP"
        case .moving: "moving"
        case .error: "error"
        }
    }

    private func describe(_ t: Torrent) -> [String: Any] {
        ["hash": t.hash, "infohash_v1": t.infoHashV1, "infohash_v2": t.infoHashV2, "name": t.name, "size": t.selectedSize, "total_size": t.size,
         "progress": t.progress, "dlspeed": t.downloadSpeed, "upspeed": t.uploadSpeed, "priority": t.queuePosition + 1,
         "num_seeds": t.seedsConnected, "num_complete": t.seedsTotal, "num_leechs": t.peersConnected, "num_incomplete": t.peersTotal,
         "ratio": t.ratio, "popularity": t.popularity, "eta": t.eta ?? 8_640_000, "state": Self.state(t), "seq_dl": t.sequential, "f_l_piece_prio": t.firstLastPiece,
         "category": t.category, "tags": t.tags.joined(separator: ", "), "super_seeding": t.superSeeding, "force_start": t.isForced,
         "save_path": t.finalPath, "download_path": t.incompletePath, "content_path": t.contentPath, "root_path": t.fileCount > 1 ? t.contentPath : "",
         "added_on": Self.time(t.addedOn), "completion_on": Self.time(t.completedOn), "tracker": t.currentTracker,
         "trackers_count": t.trackers.count { !$0.isPeerSource }, "dl_limit": t.downloadLimit, "up_limit": t.uploadLimit,
         "downloaded": t.downloaded, "uploaded": t.uploaded, "downloaded_session": t.sessionDownloaded, "uploaded_session": t.sessionUploaded,
         "amount_left": max(0, t.selectedSize - t.completedBytes), "completed": t.completedBytes, "time_active": t.activeTime, "seeding_time": t.seedingTime,
         "last_activity": Self.time(t.lastActivity), "seen_complete": Self.time(t.lastSeenComplete), "auto_tmm": t.isAutoManaged,
         "availability": t.availability, "reannounce": t.nextAnnounce, "comment": t.comment, "private": t.isPrivate, "has_metadata": t.hasMetadata,
         "ratio_limit": t.ratioLimit ?? -2, "seeding_time_limit": t.seedTimeLimit ?? -2, "inactive_seeding_time_limit": t.inactiveSeedTimeLimit ?? -2,
         "max_ratio": t.ratioLimit ?? (TorrentSettings.maxRatioEnabled ? TorrentSettings.maxRatio : -1),
         "max_seeding_time": t.seedTimeLimit ?? (TorrentSettings.maxSeedingMinutesEnabled ? TorrentSettings.maxSeedingMinutes : -1),
         "max_inactive_seeding_time": t.inactiveSeedTimeLimit ?? (TorrentSettings.maxInactiveMinutesEnabled ? TorrentSettings.maxInactiveMinutes : -1),
         "magnet_uri": engine.magnetLink(for: t.id) ?? ""]
    }

    private var categories: [String: Any] {
        Dictionary(uniqueKeysWithValues: model.categoryNames.map { ($0, ["name": $0, "savePath": model.categoryPath($0) ?? ""]) })
    }

    private func sync(_ name: String, _ fields: [String: String]) throws -> HTTPResponse {
        responseID += 1
        if name == "sync/torrentPeers" {
            let torrent = try one(fields)
            engine.setDetailFocus(torrent.id)   // peers are only read for the torrent in focus
            let peers = torrent.peers.map { peer in
                (peer.address, ["ip": peer.ip, "port": peer.port, "client": peer.client, "progress": peer.progress, "dl_speed": peer.downSpeed, "up_speed": peer.upSpeed,
                                "downloaded": peer.downloaded, "uploaded": peer.uploaded, "flags": peer.flags, "connection": peer.connection] as [String: Any])
            }
            return .json(["rid": responseID, "full_update": true, "peers": Dictionary(peers) { first, _ in first }])
        }
        guard name == "sync/maindata" else { throw Failure(status: 404) }
        var state = transferInfo
        state["alltime_dl"] = model.stats.allTimeDownload
        state["alltime_ul"] = model.stats.allTimeUpload
        state["free_space_on_disk"] = model.freeDiskSpace ?? 0
        state["use_alt_speed_limits"] = model.alternativeSpeedLimits
        state["queueing"] = TorrentSettings.queueingEnabled
        state["refresh_interval"] = 1500
        let hosts = Dictionary(grouping: model.torrents.flatMap { t in t.trackers.filter { !$0.isPeerSource }.map { ($0.url, t.hash) } }, by: \.0).mapValues { $0.map(\.1) }
        return .json(["rid": responseID, "full_update": true, "server_state": state, "categories": categories, "tags": model.tagNames, "trackers": hosts,
                      "torrents": Dictionary(model.torrents.map { ($0.hash, describe($0)) }) { first, _ in first }])
    }

    private var transferInfo: [String: Any] {
        let alternative = model.alternativeSpeedLimits
        return ["dl_info_speed": model.stats.downloadSpeed, "dl_info_data": model.stats.downloadSession, "up_info_speed": model.stats.uploadSpeed, "up_info_data": model.stats.uploadSession,
                "dl_rate_limit": (alternative ? TorrentSettings.altDownloadKiB : TorrentSettings.globalDownloadKiB) * 1024,
                "up_rate_limit": (alternative ? TorrentSettings.altUploadKiB : TorrentSettings.globalUploadKiB) * 1024,
                "dht_nodes": model.stats.dhtNodes, "connection_status": model.stats.connection == .online ? "connected" : model.stats.connection == .firewalled ? "firewalled" : "disconnected"]
    }

    private func transfer(_ name: String, _ fields: [String: String]) throws -> HTTPResponse {
        switch name {
        case "transfer/info": return .json(transferInfo)
        case "transfer/speedLimitsMode": return .text(model.alternativeSpeedLimits ? "1" : "0")
        case "transfer/toggleSpeedLimitsMode": model.alternativeSpeedLimits.toggle()
        case "transfer/setSpeedLimitsMode": model.alternativeSpeedLimits = fields["mode"] == "1"
        case "transfer/downloadLimit": return .text(String(transferInfo["dl_rate_limit"] as? Int ?? 0))
        case "transfer/uploadLimit": return .text(String(transferInfo["up_rate_limit"] as? Int ?? 0))
        case "transfer/setDownloadLimit", "transfer/setUploadLimit":
            let limit = max(0, Int(fields["limit"] ?? "") ?? 0) / 1024, isDownload = name.hasSuffix("DownloadLimit")
            let key = model.alternativeSpeedLimits ? (isDownload ? "altDownloadKiB" : "altUploadKiB") : (isDownload ? "globalDownloadKiB" : "globalUploadKiB")
            UserDefaults.standard.set(limit, forKey: key)
            engine.reloadSettings()
        case "transfer/banPeers":
            model.banPeers(Set((fields["peers"] ?? "").split(separator: "|").compactMap { URLComponents(string: "x://\($0)")?.host?.trimmingCharacters(in: CharacterSet(charactersIn: "[]")) }))
        default: throw Failure(status: 404)
        }
        return .text("")
    }

    // MARK: Torrents

    private func one(_ fields: [String: String]) throws -> Torrent {
        guard let torrent = model.torrents.first(where: { $0.hash == fields["hash"]?.lowercased() }) else { throw Failure(status: 404) }
        return torrent
    }

    private func several(_ fields: [String: String]) throws -> [Torrent] {
        guard let hashes = fields["hashes"] else { throw Failure(status: 400) }
        if hashes == "all" { return model.torrents }
        let wanted = Set(hashes.lowercased().split(separator: "|").map(String.init))
        return model.torrents.filter { wanted.contains($0.hash) }
    }

    private static func words(_ text: String?, _ separator: Character) -> [String] {
        (text ?? "").split(separator: separator).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    /// Addresses with | between them, each encoded once more, as in qBittorrent since API 2.11.3.
    private static func addresses(_ text: String?) -> [String] { words(text, "|").map { $0.removingPercentEncoding ?? $0 } }

    private static func filter(_ name: String) -> (Torrent) -> Bool {
        switch name {
        case "downloading": { StatusFilter.downloading.matches($0) }
        case "seeding", "uploading": { StatusFilter.seeding.matches($0) }
        case "completed": { StatusFilter.completed.matches($0) }
        case "stopped", "paused": { StatusFilter.stopped.matches($0) }
        case "running", "resumed": { StatusFilter.running.matches($0) }
        case "active": { StatusFilter.active.matches($0) }
        case "inactive": { StatusFilter.inactive.matches($0) }
        case "stalled": { StatusFilter.stalled.matches($0) }
        case "stalled_uploading": { StatusFilter.stalledUploading.matches($0) }
        case "stalled_downloading": { StatusFilter.stalledDownloading.matches($0) }
        case "checking": { StatusFilter.checking.matches($0) }
        case "moving": { StatusFilter.moving.matches($0) }
        case "errored": { StatusFilter.errored.matches($0) }
        default: { _ in true }
        }
    }

    private func torrents(_ name: String, _ fields: [String: String], _ request: HTTPRequest) throws -> HTTPResponse {
        switch name {
        case "torrents/info":
            var list = fields["hashes"] == nil ? model.torrents : try several(fields)
            list = list.filter(Self.filter(fields["filter"] ?? "all"))
            if let category = fields["category"] { list = list.filter { $0.category == category } }
            if let tag = fields["tag"] { list = list.filter { tag.isEmpty ? $0.tags.isEmpty : $0.tags.contains(tag) } }
            var rows = list.map(describe)
            if let key = fields["sort"], !key.isEmpty {
                rows.sort { a, b in
                    if let a = a[key] as? NSNumber, let b = b[key] as? NSNumber { return a.compare(b) == .orderedAscending }
                    return "\(a[key] ?? "")".localizedStandardCompare("\(b[key] ?? "")") == .orderedAscending
                }
                if fields["reverse"] == "true" { rows.reverse() }
            }
            var offset = Int(fields["offset"] ?? "") ?? 0
            if offset < 0 { offset = max(0, rows.count + offset) }
            rows = Array(rows.dropFirst(offset))
            if let limit = Int(fields["limit"] ?? ""), limit > 0 { rows = Array(rows.prefix(limit)) }
            return .json(rows)
        case "torrents/count": return .text(String(model.torrents.count))
        case "torrents/properties":
            let t = try one(fields)
            var result = describe(t)
            result.merge(["creation_date": Self.time(t.creationDate), "piece_size": t.pieceLength, "pieces_num": t.pieceCount, "pieces_have": t.piecesHave,
                          "created_by": t.createdBy, "total_wasted": t.wasted, "total_uploaded": t.uploaded, "total_downloaded": t.downloaded,
                          "total_uploaded_session": t.sessionUploaded, "total_downloaded_session": t.sessionDownloaded, "time_elapsed": t.activeTime,
                          "nb_connections": t.connectionsCurrent, "nb_connections_limit": t.connectionsLimit, "share_ratio": t.ratio,
                          "addition_date": Self.time(t.addedOn), "completion_date": Self.time(t.completedOn), "dl_speed": t.downloadSpeed, "up_speed": t.uploadSpeed,
                          "seeds": t.seedsConnected, "seeds_total": t.seedsTotal, "peers": t.peersConnected, "peers_total": t.peersTotal, "last_seen": Self.time(t.lastSeenComplete),
                          "is_private": t.isPrivate]) { $1 }
            return .json(result)
        case "torrents/trackers":
            return .json(try one(fields).trackers.map { tracker in
                let status: Int = switch tracker.status { case .disabled: 0; case .notContacted: 1; case .working: 2; case .updating: 3; case .notWorking: 4 }
                return ["url": tracker.url, "status": status, "tier": Int(tracker.tier) ?? -1, "num_seeds": tracker.seeds ?? -1, "num_leeches": tracker.leeches ?? -1,
                        "num_downloaded": tracker.downloaded ?? -1, "num_peers": -1, "msg": tracker.message] as [String: Any]
            })
        case "torrents/webseeds": return .json(engine.webSeedsAndPieces(try one(fields).id).webSeeds.map { ["url": $0] })
        case "torrents/files":
            let chosen = Set(Self.words(fields["indexes"], "|").compactMap(Int.init))
            return .json(engine.files(try one(fields).id).filter { chosen.isEmpty || chosen.contains($0.index) }.map {
                ["index": $0.index, "name": $0.path, "size": $0.size, "progress": $0.progress, "availability": -1, "is_seed": $0.progress >= 1,
                 "priority": [FilePriority.skip: 0, .normal: 1, .high: 6, .maximal: 7][$0.priority] ?? 1, "piece_range": [0, 0]] as [String: Any]
            })
        case "torrents/pieceStates":
            // Here 1 means "being downloaded" and 2 "there"; in the engine it is the other way round.
            return .json(engine.webSeedsAndPieces(try one(fields).id).pieces.map { [0, 2, 1][min(Int($0), 2)] })
        case "torrents/export":
            guard let data = engine.torrentData(try one(fields).id) else { throw Failure(status: 409) }
            return HTTPResponse(type: "application/x-bittorrent", body: data)
        case "torrents/add": return try add(fields, request)
        case "torrents/stop", "torrents/pause": model.stop(Set(try several(fields).map(\.id)))
        case "torrents/start", "torrents/resume": model.start(Set(try several(fields).map(\.id)))
        case "torrents/delete": model.remove(Set(try several(fields).map(\.id)), files: fields["deleteFiles"] == "true" ? .erase : .keep)
        case "torrents/recheck": try several(fields).forEach { model.forceRecheck($0.id) }
        case "torrents/reannounce": try several(fields).forEach { model.forceReannounce($0.id) }
        case "torrents/increasePrio": model.queueMove(Set(try several(fields).map(\.id)), .up)
        case "torrents/decreasePrio": model.queueMove(Set(try several(fields).map(\.id)), .down)
        case "torrents/topPrio": model.queueMove(Set(try several(fields).map(\.id)), .top)
        case "torrents/bottomPrio": model.queueMove(Set(try several(fields).map(\.id)), .bottom)
        case "torrents/setForceStart":
            for t in try several(fields) { if fields["value"] == "true" { model.forceStart(t.id) } else { engine.resume(t.id) } }
        case "torrents/setSuperSeeding": try several(fields).forEach { engine.setSuperSeeding($0.id, enabled: fields["value"] == "true") }
        case "torrents/setAutoManagement": try several(fields).forEach { engine.setAutoManaged($0.id, enabled: fields["enable"] == "true") }
        case "torrents/toggleSequentialDownload": try several(fields).forEach { model.setSequential($0.id, enabled: !$0.sequential) }
        case "torrents/toggleFirstLastPiecePrio": try several(fields).forEach { model.setFirstLastPiece($0.id, enabled: !$0.firstLastPiece) }
        case "torrents/downloadLimit": return .json(Dictionary(try several(fields).map { ($0.hash, $0.downloadLimit) }) { first, _ in first })
        case "torrents/uploadLimit": return .json(Dictionary(try several(fields).map { ($0.hash, $0.uploadLimit) }) { first, _ in first })
        case "torrents/setDownloadLimit": try several(fields).forEach { model.setDownloadLimit($0.id, kiB: Self.kiB(fields["limit"])) }
        case "torrents/setUploadLimit": try several(fields).forEach { model.setUploadLimit($0.id, kiB: Self.kiB(fields["limit"])) }
        case "torrents/setShareLimits":
            // -2 follows the global limit, -1 is none.
            for t in try several(fields) {
                if let ratio = Double(fields["ratioLimit"] ?? "") { model.setRatioLimit(t.id, ratio: ratio == -2 ? nil : ratio) }
                if let minutes = Int(fields["seedingTimeLimit"] ?? "") { model.setSeedTimeLimit(t.id, minutes: minutes == -2 ? nil : minutes) }
                if let minutes = Int(fields["inactiveSeedingTimeLimit"] ?? "") { engine.setInactiveSeedTimeLimit(t.id, minutes: minutes == -2 ? nil : minutes) }
            }
        case "torrents/setLocation":
            guard let path = fields["location"], path.hasPrefix("/") else { throw Failure(status: 400, text: "Save path cannot be empty") }
            try several(fields).forEach { engine.setLocation($0.id, path: path) }
        case "torrents/rename":
            guard let new = fields["name"], !new.isEmpty else { throw Failure(status: 409) }
            model.renameTorrent(try one(fields).id, name: new)
        case "torrents/setComment": try several(fields).forEach { engine.setComment($0.id, fields["comment"] ?? "") }
        case "torrents/renameFile", "torrents/renameFolder":
            guard let old = fields["oldPath"], let new = fields["newPath"], !new.isEmpty, !new.hasPrefix("/"), !new.split(separator: "/").contains("..") else { throw Failure(status: 400) }
            let torrent = try one(fields), isFolder = name.hasSuffix("Folder")
            let targets = engine.files(torrent.id).filter { isFolder ? $0.path.hasPrefix(old + "/") : $0.path == old }
            guard !targets.isEmpty else { throw Failure(status: 409) }
            for file in targets { engine.renameFile(torrent.id, index: file.index, path: isFolder ? new + file.path.dropFirst(old.count) : new) }
        case "torrents/filePrio":
            let priority: FilePriority = switch fields["priority"] { case "0": .skip; case "6": .high; case "7": .maximal; default: .normal }
            engine.setFilePriorities(try one(fields).id, indices: Self.words(fields["id"], "|").compactMap(Int.init), priority: priority)
        case "torrents/addTrackers": model.addTrackers(try one(fields).id, urls: Self.words(fields["urls"], "\n"))
        case "torrents/removeTrackers": model.removeTrackers(try one(fields).id, urls: Self.addresses(fields["urls"]))
        case "torrents/editTracker": model.replaceTracker(try one(fields).id, fields["origUrl"] ?? fields["url"] ?? "", with: fields["newUrl"] ?? "")
        case "torrents/addWebSeeds": engine.addWebSeeds(try one(fields).id, urls: Self.addresses(fields["urls"]))
        case "torrents/removeWebSeeds": engine.removeWebSeeds(try one(fields).id, urls: Self.addresses(fields["urls"]))
        case "torrents/addPeers":
            let peers = Self.words(fields["peers"], "|")
            try several(fields).forEach { _ = engine.addPeers($0.id, addresses: peers) }
        case "torrents/categories": return .json(categories)
        case "torrents/createCategory", "torrents/editCategory":
            guard let category = fields["category"], !category.isEmpty else { throw Failure(status: 400) }
            guard model.categoryNames.contains(category) == name.hasSuffix("editCategory") else { throw Failure(status: 409) }
            model.createCategory(category)
            if let path = fields["savePath"] { model.setCategoryPath(category, path: path) }
        case "torrents/removeCategories": Self.words(fields["categories"], "\n").forEach(model.deleteCategory)
        case "torrents/setCategory":
            let category = fields["category"] ?? ""
            guard category.isEmpty || model.categoryNames.contains(category) else { throw Failure(status: 409) }
            try several(fields).forEach { model.setCategory($0.id, category) }
        case "torrents/tags": return .json(model.tagNames)
        case "torrents/createTags": Self.words(fields["tags"], ",").forEach(model.createTag)
        case "torrents/deleteTags": Self.words(fields["tags"], ",").forEach(model.deleteTag)
        case "torrents/addTags", "torrents/removeTags", "torrents/setTags":
            let tags = Set(Self.words(fields["tags"], ","))
            for t in try several(fields) {
                let old = Set(t.tags)
                let new = name.hasSuffix("addTags") ? old.union(tags) : name.hasSuffix("setTags") ? tags : tags.isEmpty ? [] : old.subtracting(tags)
                engine.setTags(t.id, tags: new.sorted())
            }
        default: throw Failure(status: 404)
        }
        return .text("")
    }

    private static func kiB(_ bytes: String?) -> Int { max(0, Int(bytes ?? "") ?? 0) / 1024 }

    private func add(_ fields: [String: String], _ request: HTTPRequest) throws -> HTTPResponse {
        var options = AddOptions.defaults
        func flag(_ name: String) -> Bool? { fields[name].map { $0 == "true" } }
        if let path = fields["savepath"], path.hasPrefix("/") { options.savePath = path; options.isAutoManaged = false }
        if let automatic = flag("autoTMM") { options.isAutoManaged = automatic }
        if let path = fields["downloadPath"], path.hasPrefix("/"), flag("useDownloadPath") != false { options.incompletePath = path }
        if flag("useDownloadPath") == false { options.incompletePath = "" }
        if let category = fields["category"] { options.category = category }
        options.tags = Self.words(fields["tags"], ",")
        if let stopped = flag("stopped") ?? flag("paused") { options.startStopped = stopped }
        options.skipHashCheck = flag("skip_checking") ?? false
        options.sequential = flag("sequentialDownload") ?? false
        options.firstLastPiece = flag("firstLastPiecePrio") ?? false
        if let top = flag("addToTopOfQueue") { options.topOfQueue = top }
        options.name = fields["rename"] ?? ""
        options.downloadLimit = max(0, Int(fields["dlLimit"] ?? "") ?? 0)
        options.uploadLimit = max(0, Int(fields["upLimit"] ?? "") ?? 0)
        func limit<Value: Equatable & SignedNumeric>(_ value: Value?) -> Value? { value == -2 ? nil : value }
        options.ratioLimit = limit(Double(fields["ratioLimit"] ?? ""))
        options.seedTimeLimit = limit(Int(fields["seedingTimeLimit"] ?? ""))
        options.inactiveSeedTimeLimit = limit(Int(fields["inactiveSeedingTimeLimit"] ?? ""))
        switch fields["contentLayout"] { case "Original": options.contentLayout = .original; case "Subfolder": options.contentLayout = .subfolder; case "NoSubfolder": options.contentLayout = .noSubfolder; default: break }
        switch fields["stopCondition"] { case "None": options.stopCondition = .none; case "MetadataReceived": options.stopCondition = .metadataReceived; case "FilesChecked": options.stopCondition = .filesChecked; default: break }

        var added = false
        for link in AppModel.links(in: fields["urls"] ?? "") {
            if !AppModel.isWebAddress(link.absoluteString) {
                guard let inspection = model.inspect(link.absoluteString, isFile: false), inspection.existingID == nil else { continue }
            }
            model.add(link.absoluteString, options: options)
            added = true
        }
        for part in request.parts where part.fileName != nil {
            // Named by us: the name in the request could lead anywhere.
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".torrent")
            guard (try? part.data.write(to: file)) != nil else { continue }
            guard let inspection = model.inspect(file.path, isFile: true) else { throw Failure(status: 415, text: "Error: the file is not a valid torrent file.") }
            guard inspection.existingID == nil else { continue }
            model.add(file.path, isFile: true, options: options)
            added = true
        }
        return .text(added ? "Ok." : "Fails.")
    }

    // MARK: RSS

    private func rss(_ name: String, _ fields: [String: String]) throws -> HTTPResponse {
        let store = model.rss
        func feed(_ path: String?) -> RSSFeed? { store.feeds.first { $0.path == path } }
        switch name {
        case "rss/addFolder": store.addFolder(RSSStore.name(of: fields["path"] ?? ""), in: RSSStore.parent(of: fields["path"] ?? ""))
        case "rss/addFeed":
            guard let url = fields["url"], AppModel.isWebAddress(url) else { throw Failure(status: 400) }
            guard let id = store.addFeed(url, in: RSSStore.parent(of: fields["path"] ?? "")) else { throw Failure(status: 409) }
            if let path = fields["path"], !path.isEmpty { store.renameFeed(id, to: RSSStore.name(of: path)) }
        case "rss/setFeedURL":
            guard let feed = feed(fields["path"]), let url = fields["url"], AppModel.isWebAddress(url) else { throw Failure(status: 409) }
            store.setURL(feed.id, url)
        case "rss/removeItem": if let feed = feed(fields["path"]) { store.removeFeeds([feed.id]) } else if let path = fields["path"], !path.isEmpty { store.removeFolder(path) }
        case "rss/moveItem":
            guard let feed = feed(fields["itemPath"]), let target = fields["destPath"], !target.isEmpty else { throw Failure(status: 409) }
            store.moveFeed(feed.id, to: RSSStore.parent(of: target))
            store.renameFeed(feed.id, to: RSSStore.name(of: target))
        case "rss/refreshItem": if let feed = feed(fields["itemPath"]) { store.refresh([feed.id]) } else { store.refreshAll() }
        case "rss/markAsRead":
            guard let feed = feed(fields["itemPath"]) else { throw Failure(status: 409) }
            if let article = fields["articleId"] { store.markRead([article], in: feed.id) } else { store.markAllRead([feed.id]) }
        case "rss/items":
            let withArticles = fields["withData"] == "true"
            func tree(_ parent: String) -> [String: Any] {
                var level: [String: Any] = [:]
                for path in store.folders where RSSStore.parent(of: path) == parent { level[RSSStore.name(of: path)] = tree(path) }
                for feed in store.feeds where feed.folder == parent {
                    var item: [String: Any] = ["uid": feed.id, "url": feed.url]
                    if withArticles {
                        item.merge(["title": feed.name, "isLoading": feed.isLoading, "hasError": feed.error != nil, "lastBuildDate": "", "articles": feed.articles.map {
                            ["id": $0.id, "title": $0.title, "date": $0.date.formatted(.iso8601), "author": $0.author, "description": $0.description,
                             "link": $0.link, "torrentURL": $0.torrentURL, "isRead": $0.isRead] as [String: Any]
                        }]) { $1 }
                    }
                    level[feed.name] = item
                }
                return level
            }
            return .json(tree(""))
        case "rss/rules": return .json(Dictionary(store.rules.map { ($0.name, $0.json) }) { first, _ in first })
        case "rss/setRule":
            guard let rule = fields["ruleName"], !rule.isEmpty, let json = try? JSONSerialization.jsonObject(with: Data((fields["ruleDef"] ?? "").utf8)) as? [String: Any] else { throw Failure(status: 400) }
            store.setRules(store.rules.filter { $0.name != rule } + [RSSRule(name: rule, json: json)])
        case "rss/renameRule":
            guard let new = fields["newRuleName"], !new.isEmpty, !store.rules.contains(where: { $0.name == new }) else { throw Failure(status: 409) }
            store.setRules(store.rules.map { rule in var rule = rule; if rule.name == fields["ruleName"] { rule.name = new }; return rule })
        case "rss/removeRule": store.setRules(store.rules.filter { $0.name != fields["ruleName"] })
        case "rss/matchingArticles":
            guard let rule = store.rules.first(where: { $0.name == fields["ruleName"] }) else { throw Failure(status: 409) }
            return .json(Dictionary(grouping: store.matches(rule), by: \.feed).mapValues { $0.map(\.article.title) })
        default: throw Failure(status: 404)
        }
        return .text("")
    }

    // MARK: Search

    private func search(_ name: String, _ fields: [String: String]) throws -> HTTPResponse {
        let store = model.search
        func job() throws -> SearchJob {
            guard let job = store.jobs.first(where: { $0.id == Int(fields["id"] ?? "") }) else { throw Failure(status: 404) }
            return job
        }
        func describe(_ job: SearchJob) -> [String: Any] { ["id": job.id, "status": job.state == .running ? "Running" : "Stopped", "total": job.results.count] }
        switch name {
        case "search/start":
            let plugins = Self.words(fields["plugins"], "|")
            let chosen: Set<String>? = plugins == ["enabled"] || plugins.isEmpty ? nil : plugins == ["all"] ? Set(store.plugins.map(\.id)) : Set(plugins)
            guard let job = store.search(fields["pattern"] ?? "", category: fields["category"] ?? "all", plugins: chosen) else { throw Failure(status: 409) }
            return .json(["id": job.id])
        case "search/stop": try job().stop()
        case "search/delete": store.close(try job().id)
        case "search/status": return .json(try fields["id"] == nil ? store.jobs.map(describe) : [describe(job())])
        case "search/results":
            let job = try job()
            var results = job.results[...]
            results = results.dropFirst(max(0, Int(fields["offset"] ?? "") ?? 0))
            if let limit = Int(fields["limit"] ?? ""), limit > 0 { results = results.prefix(limit) }
            return .json(["status": job.state == .running ? "Running" : "Stopped", "total": job.results.count, "results": results.map {
                ["fileName": $0.name, "fileUrl": $0.link, "fileSize": $0.size, "nbSeeders": $0.seeds, "nbLeechers": $0.leechers, "engineName": $0.plugin,
                 "siteUrl": $0.pluginName, "descrLink": $0.page, "pubDate": Self.time($0.date)] as [String: Any]
            }])
        case "search/plugins":
            return .json(store.plugins.map { plugin in
                ["name": plugin.id, "fullName": plugin.name, "url": plugin.url, "version": plugin.version, "enabled": plugin.isEnabled,
                 "supportedCategories": plugin.categories.map { ["id": $0, "name": $0.capitalized] }] as [String: Any]
            })
        case "search/enablePlugin": Self.words(fields["names"], "|").forEach { store.setEnabled($0, fields["enable"] == "true") }
        default: throw Failure(status: 404)
        }
        return .text("")
    }
}
