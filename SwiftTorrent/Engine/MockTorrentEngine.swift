import Foundation

/// Serves the sample data and applies edits in memory. Stands in for a real engine so the
/// UI is fully exercisable without a backend.
final class MockTorrentEngine: TorrentEngine {
    private(set) var torrents: [Torrent]
    let speedHistory: [SpeedSample]
    private(set) var stats: SessionStats

    var onChange: (() -> Void)?
    var onEvents: (([EngineEvent]) -> Void)?

    /// Name and folder of the categories that were made here.
    private var categories: [String: String] = [:]
    private var tags: Set<String> = []

    init() {
        let data = MockData.make()
        torrents = data.torrents
        if let count = ProcessInfo.processInfo.environment["QBT_MOCK_COUNT"].flatMap(Int.init) { torrents = MockData.many(count) }
        speedHistory = data.speedHistory
        stats = SessionStats(
          dhtNodes: 193,
         downloadSpeed: 12_058_624,
          downloadSession: 3_770_981_285,
         uploadSpeed: 2_831_769, uploadSession: 91_750_400,
         connection: .online
        )
    }

    func start() {
        onChange?()
        guard torrents.count > 100 else { return }
        // A long list is there to test the speed, so its numbers move like real ones.
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.moveNumbers() }
        RunLoop.main.add(timer, forMode: .common)
    }

    private func moveNumbers() {
        for index in torrents.indices {
            if torrents[index].state == .downloading { torrents[index].downloadSpeed = .random(in: 100_000...9_000_000) }
            if torrents[index].state == .uploading { torrents[index].uploadSpeed = .random(in: 0...900_000) }
        }
        onChange?()
    }

    func addMagnet(_ uri: String) {
        // No real download in the mock build.
    }

    func pause(_ id: Torrent.ID) {
        update(id) { torrent in
            if torrent.state.isSeeding { torrent.state = .pausedUpload }
            else { torrent.state = .pausedDownload }
            torrent.downloadSpeed = 0
            torrent.uploadSpeed = 0
        }
    }

    func resume(_ id: Torrent.ID) {
        update(id) { torrent in
            switch torrent.state {
            case .pausedUpload: torrent.state = .uploading
            case .pausedDownload: torrent.state = torrent.progress >= 1 ? .uploading : .downloading
            default: break
            }
        }
    }

    func remove(_ id: Torrent.ID, files: RemovedFiles) {
        torrents.removeAll { $0.id == id }
        onChange?()
    }

    func toggleFileSelection(torrentID: Torrent.ID, fileID: TorrentFile.ID) {
        guard let index = torrents.firstIndex(where: { $0.id == torrentID }) else { return }
        Self.toggle(&torrents[index].files, target: fileID)
        onChange?()
    }

    func setFilePriority(torrentID: Torrent.ID, fileID: TorrentFile.ID, priority: FilePriority) {
        guard let index = torrents.firstIndex(where: { $0.id == torrentID }) else { return }
        Self.set(&torrents[index].files, target: fileID, priority)
        onChange?()
    }

    func setAllFiles(torrentID: Torrent.ID, selected: Bool) {
        guard let index = torrents.firstIndex(where: { $0.id == torrentID }) else { return }
        Self.setAll(&torrents[index].files, selected: selected)
        onChange?()
    }

    func setCategory(_ id: Torrent.ID, category: String) { update(id) { $0.category = category } }
    func allCategoryNames() -> [String] { Array(categories.keys) }
    func categoryPath(_ name: String) -> String? { categories[name].flatMap { $0.isEmpty ? nil : $0 } }
    func createCategory(_ name: String) { if categories[name] == nil { setCategoryPath(name, path: "") } }
    func setCategoryPath(_ name: String, path: String) { categories[name] = path; onChange?() }
    func deleteCategory(_ name: String) {
        categories[name] = nil
        for index in torrents.indices where torrents[index].category == name { torrents[index].category = "" }
        onChange?()
    }
    func allTagNames() -> [String] { Array(tags) }
    /// The torrents themselves need the real engine.
    func importTorrents(_ torrents: [QBittorrentLibrary.Entry], categories: [String: String], tags: [String], startRunning: Bool) {
        self.categories.merge(categories) { own, _ in own }
        self.tags.formUnion(tags)
        onChange?()
    }

    func createTag(_ name: String) { tags.insert(name); onChange?() }
    func deleteTag(_ name: String) {
        tags.remove(name)
        for index in torrents.indices { torrents[index].tags.removeAll { $0 == name } }
        onChange?()
    }
    func setTags(_ id: Torrent.ID, tags: [String]) { update(id) { $0.tags = tags } }
    func renameTorrent(_ id: Torrent.ID, name: String) { update(id) { $0.name = name } }
    func setSuperSeeding(_ id: Torrent.ID, enabled: Bool) { update(id) { $0.superSeeding = enabled } }
    func setAutoManaged(_ id: Torrent.ID, enabled: Bool) { update(id) { $0.isAutoManaged = enabled } }
    func setSequential(_ id: Torrent.ID, enabled: Bool) { update(id) { $0.sequential = enabled } }
    func setFirstLastPiece(_ id: Torrent.ID, enabled: Bool) { update(id) { $0.firstLastPiece = enabled } }
    func magnetLink(for id: Torrent.ID) -> String? { "magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567" }

    func inspect(_ source: String, isFile: Bool) -> AddInspection? {
        guard isFile || source.lowercased().hasPrefix("magnet:") else { return nil }
        let languages = "ara bul chi hrv cze dan dut eng est fin fre ger gre heb hun ice ind ita jpn kor lav lit may nob pol por rum rus spa swe tur vie".split(separator: " ")
        let names = source.contains("Season") ? (1...6).flatMap { ["Show.S01E0\($0).mkv", "Show.S01E0\($0).en.srt"] } + ["Show.nfo"]
            : source.contains("Single") ? ["Single.iso"] : ["Spring.2019.2160p.mkv"] + languages.map { "Subs/\($0).srt" } + ["Poster.jpg", "Read me.txt"]
        let files = isFile ? names.enumerated().map { AddFile(path: "Sample/\($1)", size: Int64(1_900_000_000 / ($0 * 400 + 1))) } : []
        // A file named after a torrent in the list is that torrent, with two new trackers.
        let name = ((source as NSString).lastPathComponent as NSString).deletingPathExtension
        if isFile, let torrent = torrents.first(where: { $0.name.hasPrefix(name) }) {
            return AddInspection(infoHash: "", name: torrent.name, trackers: ["udp://tracker.opentrackr.org:1337/announce", "udp://open.stealth.si:80/announce", "https://tracker.example.org/announce"], existingID: torrent.id)
        }
        return AddInspection(infoHash: "0123456789abcdef0123456789abcdef01234567",
                             name: isFile ? ((source as NSString).lastPathComponent as NSString).deletingPathExtension : "Sample torrent",
                             trackers: [], existingID: nil, hasMetadata: isFile,
                             totalSize: files.reduce(0) { $0 + $1.size }, files: files)
    }

    private func update(_ id: Torrent.ID, _ body: (inout Torrent) -> Void) {
        guard let index = torrents.firstIndex(where: { $0.id == id }) else { return }
        body(&torrents[index])
        onChange?()
    }

    private static func toggle(_ files: inout [TorrentFile], target: TorrentFile.ID) {
        for i in files.indices {
            if files[i].id == target {
                let newValue = !files[i].isSelected
                files[i].isSelected = newValue
                if files[i].children != nil {
                    setAll(&files[i].children!, selected: newValue)
                }
                return
            }
            if files[i].children != nil {
                toggle(&files[i].children!, target: target)
            }
        }
    }

    private static func set(_ files: inout [TorrentFile], target: TorrentFile.ID, _ priority: FilePriority) {
        for i in files.indices {
            if files[i].id == target {
                files[i].priority = priority
                files[i].isSelected = priority != .skip
            }
            if files[i].children != nil { set(&files[i].children!, target: target, priority) }
        }
    }

    private static func setAll(_ files: inout [TorrentFile], selected: Bool) {
        for i in files.indices {
            files[i].isSelected = selected
            if files[i].children != nil {
                setAll(&files[i].children!, selected: selected)
            }
        }
    }
}
