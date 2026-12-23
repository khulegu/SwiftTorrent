import Foundation

/// What the original qBittorrent app has saved on this Mac: its torrents, categories and the
/// settings this app has too. Only ever read, never written.
struct QBittorrentLibrary {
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
                }
            }
        }
    }

    private static func readCategories(_ file: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: file),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return json.mapValues { value in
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
        return settings
    }

    static func tags(fromINI text: String) -> [String] {
        parseList(parseINI(text, unescapes: false)["BitTorrent/Session/Tags"] ?? "").filter { !$0.isEmpty && $0 != "@Invalid()" }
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

    /// Undoes Qt's quoting: "…" around the value, \\ and \" inside it, \xNNNN for other letters.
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
            } else {
                units += Array(String(next).utf16)
            }
        }
        return String(decoding: units, as: UTF16.self)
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
