import Foundation

/// What the original qBittorrent app has saved on this Mac: its torrents, categories and tags, the
/// settings this app has too, feeds and search plugins. Only ever read, never written.
struct QBittorrentLibrary {
    /// What can come along by itself.
    enum Part: CaseIterable { case torrents, categories, settings, plugins }

    struct Entry: Identifiable {
        var id: String              // the info hash this app knows torrents by
        var name: String
        var customName: String
        var size: Int64
        var progress: Double
        var hasMetadata: Bool
        var isStopped: Bool
        var category: String
        var tags: [String]
        var currentPath: String
        var finalPath: String
        var firstLastPiece: Bool
        var ratioLimit: Double?     // nil = follow the global limit, < 0 = none
        var seedTimeLimit: Int?     // minutes
        var resumeFile: URL
        var metadataFile: URL?
    }

    /// One setting, in this app's terms.
    struct Setting: Identifiable {
        var label: String
        var valueText: String
        var values: [String: Any]   // UserDefaults key → value
        var id: String { label }
    }

    var entries: [Entry] = []       // in queue order
    var categories: [String: String] = [:]   // name → save path, "" when it has none
    var tags: [String] = []         // all of them, also those no torrent has
    var settings: [Setting] = []
    /// Where the feeds and their rules are, when there are any.
    var feedsFolder: URL?
    var plugins: [URL] = []
    var disabledPlugins: [String] = []
    /// Files that are there but couldn't be read.
    var unreadable = 0
    /// qBittorrent can keep its torrents in one database instead of files; that isn't read.
    var usesDatabase = false

    static let bundleIdentifier = "org.qbittorrent.qBittorrent"

    static var defaultFolder: URL {
        URL.applicationSupportDirectory.appending(path: "qBittorrent", directoryHint: .isDirectory)
    }

    static var exists: Bool { FileManager.default.fileExists(atPath: backupFolder(in: defaultFolder).path) }

    /// Takes qBittorrent's data folder, or a BT_backup folder copied from anywhere.
    private static func backupFolder(in folder: URL) -> URL {
        folder.lastPathComponent == "BT_backup" ? folder : folder.appending(path: "BT_backup", directoryHint: .isDirectory)
    }

    /// Reads every file, so call it off the main thread.
    init(folder: URL) {
        let backup = Self.backupFolder(in: folder)
        let files = (try? FileManager.default.contentsOfDirectory(at: backup, includingPropertiesForKeys: nil)) ?? []
        let resumeFiles = files.filter { $0.pathExtension == "fastresume" }

        // "queue" lists the torrent ids, first in line first.
        let queue = (try? String(contentsOf: backup.appending(path: "queue"), encoding: .utf8)) ?? ""
        let positions = Dictionary(queue.split(whereSeparator: \.isNewline).enumerated().map { (String($1), $0) },
                                   uniquingKeysWith: { first, _ in first })
        func position(_ url: URL) -> Int { positions[url.deletingPathExtension().lastPathComponent] ?? .max }

        for file in resumeFiles.sorted(by: { (position($0), $0.path) < (position($1), $1.path) }) {
            let metadata = file.deletingPathExtension().appendingPathExtension("torrent")
            let hasFile = FileManager.default.fileExists(atPath: metadata.path)
            guard let entry = LTEngineBridge.readQBittorrentResume(file.path, metadata: hasFile ? metadata.path : nil) else {
                unreadable += 1
                continue
            }
            entries.append(Entry(entry, resumeFile: file, metadataFile: hasFile ? metadata : nil))
        }
        usesDatabase = resumeFiles.isEmpty
            && FileManager.default.fileExists(atPath: backup.deletingLastPathComponent().appending(path: "torrents.db").path)

        // Categories and settings live apart from the torrents and have moved between versions.
        // They describe this Mac's qBittorrent, so they don't go with a folder from elsewhere.
        guard folder.standardizedFileURL == Self.defaultFolder.standardizedFileURL else { return }
        let home = URL.homeDirectory
        let configFolders = [home.appending(path: "Library/Preferences/qBittorrent"),
                             home.appending(path: ".config/qBittorrent"), folder]
        for config in configFolders where categories.isEmpty {
            categories = Self.readCategories(config.appending(path: "categories.json"))
        }
        for config in configFolders where settings.isEmpty {
            for name in ["qBittorrent.ini", "qBittorrent.conf"] where settings.isEmpty {
                if let text = try? String(contentsOf: config.appending(path: name), encoding: .utf8) {
                    settings = Self.settings(fromINI: text)
                    tags = Self.tags(fromINI: text)
                    disabledPlugins = Self.list("SearchEngines/disabledEngines", in: text)
                }
            }
        }
        for config in configFolders where feedsFolder == nil {
            let rss = config.appending(path: "rss", directoryHint: .isDirectory)
            let feeds = Self.countFeeds(Self.json(rss.appending(path: "feeds.json"))), rules = Self.json(rss.appending(path: "download_rules.json")).count
            guard feeds + rules > 0 else { continue }
            feedsFolder = rss
            if feeds > 0 { settings.append(Setting(label: "RSS feeds", valueText: String(feeds), values: [:])) }
            if rules > 0 { settings.append(Setting(label: "RSS rules", valueText: String(rules), values: [:])) }
        }
        plugins = ((try? FileManager.default.contentsOfDirectory(at: folder.appending(path: "nova3/engines"), includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "py" && !$0.lastPathComponent.hasPrefix("_") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func json(_ file: URL) -> [String: Any] {
        (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
    }

    /// Folders are groups in groups; a feed is an address, or a group with one.
    private static func countFeeds(_ tree: [String: Any]) -> Int {
        tree.values.reduce(0) { count, value in
            guard let group = value as? [String: Any] else { return count + (value is String ? 1 : 0) }
            return count + (group["url"] is String ? 1 : countFeeds(group))
        }
    }

    // MARK: - Parts

    var parts: [Part] {
        Part.allCases.filter { part in
            switch part {
            case .torrents: !entries.isEmpty
            case .categories: !categories.isEmpty || !tags.isEmpty
            case .settings: !settings.isEmpty
            case .plugins: !plugins.isEmpty
            }
        }
    }

    /// "24 torrents", "3 categories", "5 tags" and so on.
    func summary(_ parts: Set<Part>) -> [String] {
        var items: [String] = []
        func add(_ count: Int, _ name: String, _ names: String? = nil) {
            if count > 0 { items.append(count == 1 ? "1 \(name)" : "\(count.formatted()) \(names ?? name + "s")") }
        }
        if parts.contains(.torrents) { add(entries.count, "torrent") }
        if parts.contains(.categories) { add(categories.count, "category", "categories"); add(tags.count, "tag") }
        if parts.contains(.settings) { add(settings.count, "setting") }
        if parts.contains(.plugins) { add(plugins.count, "search plugin") }
        return items
    }

    private static func readCategories(_ file: URL) -> [String: String] {
        json(file).mapValues { value in
            (value as? [String: Any])?["save_path"] as? String ?? value as? String ?? ""
        }
    }

    // MARK: - Settings

    /// qBittorrent writes only what differs from its defaults, so a missing key says nothing
    /// and is left alone.
    static func settings(fromINI text: String) -> [Setting] {
        let ini = parseINI(text)
        var settings: [Setting] = []

        func add(_ label: String, _ valueText: String, _ values: [String: Any]) {
            settings.append(Setting(label: label, valueText: valueText, values: values))
        }
        func session(_ key: String) -> String? { ini["BitTorrent/Session/" + key] }
        func list(_ key: String) -> [String] { Self.list(key, in: text) }
        func int(_ key: String) -> Int? { session(key).flatMap { Int($0) } }
        func flag(_ label: String, _ value: String?, _ key: String, inverted: Bool = false) {
            guard let value, value == "true" || value == "false" else { return }
            let on = (value == "true") != inverted
            add(label, on ? "On" : "Off", [key: on])
        }
        func speed(_ label: String, _ key: String, _ target: String) {   // stored as KiB/s
            guard let kiB = int(key), kiB >= 0 else { return }
            add(label, kiB == 0 ? "Unlimited" : Format.speed(Int64(kiB) * 1024), [target: kiB])
        }

        if let port = int("Port"), (1...65535).contains(port) { add("Port", String(port), ["listenPort": port]) }
        flag("Port forwarding", ini["Network/PortForwardingEnabled"], "portForwarding")
        if let count = int("MaxConnections"), count > 0 { add("Maximum connections", String(count), ["maxConnections": count]) }
        if let count = int("MaxUploads"), count > 0 { add("Upload slots", String(count), ["maxUploads": count]) }

        speed("Download limit", "GlobalDLSpeedLimit", "globalDownloadKiB")
        speed("Upload limit", "GlobalUPSpeedLimit", "globalUploadKiB")
        speed("Alternative download limit", "AlternativeGlobalDLSpeedLimit", "altDownloadKiB")
        speed("Alternative upload limit", "AlternativeGlobalUPSpeedLimit", "altUploadKiB")
        flag("Alternative speed limits", session("UseAlternativeGlobalSpeedLimit"), "useAltSpeedLimits")
        flag("Limits count overhead", session("IncludeOverheadInLimits"), "rateLimitOverhead")
        flag("Limits apply to µTP", session("uTPRateLimited"), "rateLimitUTP")
        flag("Limits apply to the local network", session("IgnoreLimitsOnLAN"), "rateLimitLAN", inverted: true)

        flag("DHT", session("DHTEnabled"), "enableDHT")
        flag("Peer exchange", session("PeXEnabled"), "enablePeX")
        flag("Local peer discovery", session("LSDEnabled"), "enableLSD")
        flag("Anonymous mode", session("AnonymousModeEnabled"), "anonymousMode")
        if let mode = int("Encryption"), (0...2).contains(mode) {
            add("Encryption", ["Prefer", "Require", "Disable"][mode], ["encryptionMode": mode])
        }

        flag("Queueing", session("QueueingSystemEnabled"), "queueingEnabled")
        for (label, key, target) in [("Active downloads", "MaxActiveDownloads", "maxActiveDownloads"),
                                     ("Active uploads", "MaxActiveUploads", "maxActiveUploads"),
                                     ("Active torrents", "MaxActiveTorrents", "maxActiveTotal")] {
            if let count = int(key), count == -1 || count > 0 { add(label, count < 0 ? "No limit" : String(count), [target: count]) }
        }
        if let ratio = session("GlobalMaxRatio").flatMap(Double.init) {
            add("Ratio limit", ratio < 0 ? "Off" : Format.ratio(ratio),
                ratio < 0 ? ["maxRatioEnabled": false] : ["maxRatioEnabled": true, "maxRatio": ratio])
        }
        if let minutes = int("GlobalMaxSeedingMinutes") {
            add("Seeding time limit", minutes < 0 ? "Off" : "\(minutes) min",
                minutes < 0 ? ["maxSeedingMinutesEnabled": false] : ["maxSeedingMinutesEnabled": true, "maxSeedingMinutes": minutes])
        }

        if let path = session("DefaultSavePath"), path.hasPrefix("/") { add("Download folder", path, ["downloadPath": path]) }
        flag("Add torrents stopped", session("AddTorrentStopped") ?? session("AddTorrentPaused"), "addStopped")
        flag("Pre-allocate disk space", session("Preallocation"), "preallocate")
        if let name = session("TorrentContentLayout"), let index = ["Original", "Subfolder", "NoSubfolder"].firstIndex(of: name) {
            add("Content layout", TorrentContentLayout(rawValue: index)?.label ?? name, ["defaultContentLayout": index])
        }

        // Folders and files
        /// A folder with a switch of its own here. There, an empty path is off.
        func folder(_ label: String, _ path: String?, _ switchKey: String, _ pathKey: String) {
            guard let path, path.hasPrefix("/") else { return }
            add(label, path, [switchKey: true, pathKey: path])
        }
        if session("TempPathEnabled") == "true" {
            let downloads = session("DefaultSavePath") ?? URL.homeDirectory.appending(path: "Downloads").path
            folder("Folder for incomplete torrents", session("TempPath") ?? (downloads as NSString).appendingPathComponent("temp"), "incompleteEnabled", "incompletePath")
        }
        flag(".!qB at the end of incomplete files", session("AddExtensionToIncompleteFiles"), "appendIncompleteSuffix")
        folder("Copies of torrent files", session("TorrentExportDirectory"), "copyTorrentEnabled", "copyTorrentPath")
        folder("Copies of finished torrent files", session("FinishedTorrentExportDirectory"), "copyFinishedEnabled", "copyFinishedPath")
        let excluded = list("BitTorrent/Session/ExcludedFileNames")
        if !excluded.isEmpty, let isOn = ini["BitTorrent/ExcludedFileNamesEnabled"] {
            add("File names to leave out", isOn == "true" ? excluded.joined(separator: " ") : "Off",
                ["excludedNamesEnabled": isOn == "true", "excludedNames": excluded.joined(separator: "\n")])
        }

        // New torrents
        flag("New torrents at the top of the queue", session("AddTorrentToTopOfQueue"), "addToTop")
        if let name = session("TorrentStopCondition"), let index = ["None", "MetadataReceived", "FilesChecked"].firstIndex(of: name) {
            add("Stop new torrents when", StopCondition(rawValue: index)?.label ?? name, ["stopCondition": index])
        }
        flag("Categories decide the folder", session("DisableAutoTMMByDefault"), "autoManaged", inverted: true)
        flag("Move when the category changes", session("DisableAutoTMMTriggers/CategoryChanged"), "relocateOnCategoryChange", inverted: true)
        // Two switches there, one here.
        flag("Move when a folder changes", session("DisableAutoTMMTriggers/CategorySavePathChanged") ?? session("DisableAutoTMMTriggers/DefaultSavePathChanged"),
             "relocateOnPathChange", inverted: true)
        flag("Subcategories", session("SubcategoriesEnabled"), "useSubcategories")
        let trackers = (session("AdditionalTrackers") ?? "").split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if !trackers.isEmpty {
            let isOn = session("AddTrackersEnabled") == "true"
            add("Trackers for new downloads", isOn ? String(trackers.count) : "Off", ["extraTrackersEnabled": isOn, "extraTrackers": trackers.joined(separator: "\n")])
        }
        if let address = session("AdditionalTrackersURL"), !address.isEmpty {
            let isOn = session("AddTrackersFromURLEnabled") == "true"
            add("Trackers from a web page", isOn ? address : "Off", ["extraTrackersURLEnabled": isOn, "extraTrackersURL": address])
        }

        // Speed schedule. It can be for one day of the week there, but not here.
        if session("BandwidthSchedulerEnabled") == "true",
           let days = ["EveryDay": 0, "0": 0, "Weekday": 1, "1": 1, "Weekend": 2, "2": 2][ini["Preferences/Scheduler/days"] ?? "EveryDay"] {
            let start = minutes(ini["Preferences/Scheduler/start_time"]) ?? 8 * 60, end = minutes(ini["Preferences/Scheduler/end_time"]) ?? 20 * 60
            func clock(_ minute: Int) -> String { String(format: "%d:%02d", minute / 60, minute % 60) }
            add("Speed schedule", "\(clock(start))\u{2013}\(clock(end)), \(AltSpeedSchedule.Days(rawValue: days)?.label.lowercased() ?? "")",
                ["altScheduleEnabled": true, "altScheduleStart": start, "altScheduleEnd": end, "altScheduleDays": days])
        }

        // Seeding and the queue
        if let minutes = int("GlobalMaxInactiveSeedingMinutes") {
            add("Limit without uploads", minutes < 0 ? "Off" : "\(minutes) min",
                minutes < 0 ? ["maxInactiveMinutesEnabled": false] : ["maxInactiveMinutesEnabled": true, "maxInactiveMinutes": minutes])
        }
        if let name = session("ShareLimitAction") ?? session("MaxRatioAction") {
            // Removing the files too isn't taken over: a torrent that comes along may be past its limit already.
            let action: ShareLimitAction? = switch name {
            case "Stop", "0", "RemoveWithContent", "3": .stop
            case "Remove", "1": .remove
            case "EnableSuperSeeding", "2": .superSeed
            default: nil
            }
            if let action { add("At the limit", action.label, ["shareLimitAction": action.rawValue]) }
        }
        flag("Slow torrents don\u{2019}t count in the queue", session("IgnoreSlowTorrentsForQueueing"), "ignoreSlowTorrents")
        for (label, key, target, unit) in [("Slow download", "SlowTorrentsDownloadRate", "slowDownloadKiB", "KiB/s"),
                                           ("Slow upload", "SlowTorrentsUploadRate", "slowUploadKiB", "KiB/s"),
                                           ("Slow after", "SlowTorrentsInactivityTimer", "slowSeconds", "s")] {
            if let value = int(key), value >= 0 { add(label, "\(value) \(unit)", [target: value]) }
        }

        // Connection. 0 is no limit here, -1 there.
        for (label, key, target) in [("Connections per torrent", "MaxConnectionsPerTorrent", "maxConnectionsPerTorrent"),
                                     ("Upload slots per torrent", "MaxUploadsPerTorrent", "maxUploadsPerTorrent")] {
            if let count = int(key) { add(label, count < 1 ? "No limit" : String(count), [target: max(0, count)]) }
        }
        if let name = session("BTProtocol"), let index = ["Both", "TCP", "UTP"].firstIndex(of: name) {
            add("Peer connections", ["TCP and \u{00B5}TP", "TCP", "\u{00B5}TP"][index], ["peerProtocol": index])
        }
        let interface = session("Interface") ?? "", address = session("InterfaceAddress") ?? ""
        if !interface.isEmpty || !address.isEmpty {
            add("Network interface", [interface, address].filter { !$0.isEmpty }.joined(separator: ", "), ["networkInterface": interface, "networkAddress": address])
        }
        if let proxy = proxy(ini) { settings.append(proxy) }
        if let path = session("IPFilter"), path.hasPrefix("/") {
            let isOn = session("IPFilteringEnabled") == "true"
            add("Block list", isOn ? (path as NSString).lastPathComponent : "Off",
                ["ipFilterEnabled": isOn, "ipFilterPath": path, "ipFilterTrackers": session("TrackerFilteringEnabled") == "true"])
        }
        let banned = list("State/BannedIPs")
        if !banned.isEmpty { add("Banned peers", String(banned.count), ["bannedPeers": banned.joined(separator: "\n")]) }
        return settings
    }

    /// Without the password: that one is typed again, and goes to the Keychain.
    private static func proxy(_ ini: [String: String]) -> Setting? {
        func value(_ key: String) -> String? { ini["Network/Proxy/" + key] }
        // The numbers and _PW are from before version 4.6.
        let (kind, signsIn): (ProxyConfiguration.Kind, Bool)
        switch value("Type") {
        case "HTTP", "1": (kind, signsIn) = (.http, false)
        case "HTTP_PW", "3": (kind, signsIn) = (.http, true)
        case "SOCKS5", "2": (kind, signsIn) = (.socks5, false)
        case "SOCKS5_PW", "4": (kind, signsIn) = (.socks5, true)
        case "SOCKS4", "5": (kind, signsIn) = (.socks4, false)
        default: return nil
        }
        guard let host = value("IP"), !host.isEmpty, host != "0.0.0.0" else { return nil }
        let port = value("Port").flatMap(number) ?? 8080
        let login = kind != .socks4 && (signsIn || value("AuthEnabled") == "true")
        // From version 4.6 a missing one is off. Before that it was for everything, or only for torrents.
        let isNew = Int(ini["Meta/MigrationVersion"] ?? "") ?? 0 >= 6
        let others = isNew ? nil : value("OnlyForTorrents") != "true"
        return Setting(label: "Proxy", valueText: "\(kind.label) \(host):\(port)" + (login ? ", without its password" : ""), values: [
            "proxyType": kind.rawValue, "proxyHost": host, "proxyPort": port,
            "proxyLogin": login, "proxyUser": value("Username") ?? "",
            "proxyHostnames": value("HostnameLookupEnabled") != "false",
            "proxyBitTorrent": !isNew || value("Profiles/BitTorrent") == "true",
            "proxyPeers": ini["BitTorrent/Session/ProxyPeerConnections"] == "true",
            "proxyRSS": others ?? (value("Profiles/RSS") == "true"),
            "proxyGeneral": others ?? (value("Profiles/Misc") == "true"),
        ])
    }

    static func tags(fromINI text: String) -> [String] { list("BitTorrent/Session/Tags", in: text) }

    private static func list(_ key: String, in text: String) -> [String] {
        parseList(parseINI(text, unescapes: false)[key] ?? "").filter { !$0.isEmpty && $0 != "@Invalid()" }
    }

    /// A plain number, or one that Qt wrote as "@Variant(…)": four bytes for its type, then its bytes.
    /// A port has two, a time of the day has four, in milliseconds.
    static func number(_ value: String) -> Int? {
        guard value.hasPrefix("@Variant("), value.hasSuffix(")") else { return Int(value) }
        let bytes = value.dropFirst(9).dropLast().unicodeScalars.map(\.value)
        guard (6...8).contains(bytes.count), bytes.allSatisfy({ $0 < 256 }) else { return nil }
        return bytes.dropFirst(4).reduce(0) { $0 << 8 | Int($1) }
    }

    private static func minutes(_ time: String?) -> Int? {
        time.flatMap(number).map { $0 / 60_000 }.flatMap { (0..<24 * 60).contains($0) ? $0 : nil }
    }

    /// A list in Qt's INI format: "a, b" are two values, and one with a comma in it has quotes.
    static func parseList(_ value: String) -> [String] {
        var parts = [""], isQuoted = false, isEscaped = false
        for character in value {
            if character == ",", !isQuoted { parts.append(""); continue }
            if character == "\"", !isEscaped { isQuoted.toggle() }
            isEscaped = character == "\\" && !isEscaped
            parts[parts.count - 1].append(character)
        }
        return parts.map { unescape($0.trimmingCharacters(in: .whitespaces)) }
    }

    /// Qt's INI format, with keys as "Section/Sub/Key" the way qBittorrent's code names them.
    static func parseINI(_ text: String, unescapes: Bool = true) -> [String: String] {
        var result: [String: String] = [:]
        var section = ""
        for line in text.split(whereSeparator: \.isNewline) {
            let line = line.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("["), line.hasSuffix("]") {
                section = String(line.dropFirst().dropLast())
            } else if let equals = line.firstIndex(of: "="), !line.hasPrefix(";") {
                let key = line[..<equals].replacingOccurrences(of: "\\", with: "/")
                let value = String(line[line.index(after: equals)...])
                result["\(section)/\(key)"] = unescapes ? unescape(value) : value
            }
        }
        return result
    }

    /// Undoes Qt's quoting: "…" around the value, \\, \" and \n inside it, \xNNNN for other letters,
    /// and a second @ before a text that starts with one.
    private static func unescape(_ value: String) -> String {
        var input = Substring(value)
        if input.count >= 2, input.hasPrefix("\""), input.hasSuffix("\"") { input = input.dropFirst().dropLast() }
        var units: [UInt16] = []
        while let character = input.popFirst() {
            guard character == "\\", let next = input.popFirst() else { units += Array(String(character).utf16); continue }
            if next == "x" {
                let digits = input.prefix(4).prefix { $0.isHexDigit }
                input = input.dropFirst(digits.count)
                if let unit = UInt16(digits, radix: 16) { units.append(unit) }
            } else if ("0"..."7").contains(next) {
                let digits = String(next) + input.prefix(2).prefix { ("0"..."7").contains($0) }
                input = input.dropFirst(digits.count - 1)
                if let unit = UInt16(digits, radix: 8) { units.append(unit) }
            } else if let control = ["a": 7, "b": 8, "t": 9, "n": 10, "v": 11, "f": 12, "r": 13][next] as UInt16? {
                units.append(control)
            } else {
                units += Array(String(next).utf16)
            }
        }
        let text = String(decoding: units, as: UTF16.self)
        return text.hasPrefix("@@") ? String(text.dropFirst()) : text
    }
}

private extension QBittorrentLibrary.Entry {
    init(_ entry: LTQBittorrentEntry, resumeFile: URL, metadataFile: URL?) {
        self.init(id: entry.infoHash,
                  name: entry.name.isEmpty ? entry.infoHash : entry.name,
                  customName: entry.customName,
                  size: entry.size,
                  progress: entry.progress,
                  hasMetadata: entry.hasMetadata,
                  isStopped: entry.stopped,
                  category: entry.category,
                  tags: entry.tags,
                  currentPath: entry.currentPath,
                  finalPath: entry.finalPath,
                  firstLastPiece: entry.firstLastPiecePriority,
                  ratioLimit: entry.ratioLimitThousandths == -2000 ? nil : Double(entry.ratioLimitThousandths) / 1000,
                  seedTimeLimit: entry.seedingTimeLimitMinutes == -2 ? nil : Int(entry.seedingTimeLimitMinutes),
                  resumeFile: resumeFile,
                  metadataFile: metadataFile)
    }
}
