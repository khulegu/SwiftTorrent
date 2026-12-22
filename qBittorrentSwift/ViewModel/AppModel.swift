import Foundation
import Observation

/// A single selectable row across the sidebar's STATUS and CATEGORIES sections.
/// One selection drives the whole list, matching the single highlight in the UI.
enum SidebarSelection: Hashable {
    case status(StatusFilter)
    case categoryAll
    case uncategorized
    case category(String)
    case tag(String)
    case tracker(String)
}

/// What the toolbar's "Filter by" popup matches the search text against.
enum FilterField: String, CaseIterable, Identifiable {
    case name = "Name"
    case category = "Category"
    case tag = "Tag"
    case tracker = "Tracker"

    var id: String { rawValue }
}

@Observable
final class AppModel {
    private(set) var torrents: [Torrent] = []
    private(set) var speedHistory: [SpeedSample] = []
    private(set) var stats: SessionStats = .zero

    /// Multi-selection in the torrent table: ⌘-click / ⇧-click to extend, ⌘A to select all.
    var selection = Set<Torrent.ID>() {
        didSet { engine.setDetailFocus(selectedTorrent?.id) }
    }
    var sidebarSelection: SidebarSelection? = .status(.all)

    var searchText = ""
    var fileFilterText = ""
    var filterField: FilterField = .name
    var selectedDetailTab: DetailTab = .content
    var torrentSort = [KeyPathComparator(\Torrent.name)]

    /// Throttle toggle (qBittorrent's "alternative speed limits"). Persisted so it survives
    /// relaunch; flipping it re-applies the session's rate limits immediately.
    var alternativeSpeedLimits = UserDefaults.standard.bool(forKey: "useAltSpeedLimits") {
        didSet {
            UserDefaults.standard.set(alternativeSpeedLimits, forKey: "useAltSpeedLimits")
            engine.reloadSettings()
        }
    }

    @ObservationIgnored private let engine: TorrentEngine

    // Status-bar conveniences kept stable so views don't change with the engine swap.
    var dhtNodes: Int { stats.dhtNodes }
    var globalDownSpeed: Int64 { stats.downloadSpeed }
    var globalDownSession: Int64 { stats.downloadSession }
    var globalUpSpeed: Int64 { stats.uploadSpeed }
    var globalUpSession: Int64 { stats.uploadSession }

    init(engine: TorrentEngine = MockTorrentEngine()) {
        self.engine = engine
        engine.onChange = { [weak self] in
            guard let self else { return }
            self.torrents = engine.torrents
            self.speedHistory = engine.speedHistory
            self.stats = engine.stats
            engine.setDetailFocus(self.selectedTorrent?.id)
        }
        engine.start()
        if let first = engine.torrents.first?.id { selection = [first] }
        if let tab = ProcessInfo.processInfo.environment["QBT_TAB"], let parsed = DetailTab(rawValue: tab) {
            selectedDetailTab = parsed
        }
    }

    // MARK: - Derived collections

    /// The torrent whose details fill the bottom panel: the first selected one in visible
    /// order, or the first visible torrent as a fallback so the panel is never needlessly empty.
    var selectedTorrent: Torrent? {
        if let match = filteredTorrents.first(where: { selection.contains($0.id) }) {
            return match
        }
        return filteredTorrents.first
    }

    var filteredTorrents: [Torrent] {
        var result = torrents.filter { matchesSidebar($0) }
        if !searchText.isEmpty {
            result = result.filter { matchesSearch($0) }
        }
        return result.sorted(using: torrentSort)
    }

    /// The toolbar's search box, matched against the field chosen in the "Filter by" menu.
    private func matchesSearch(_ t: Torrent) -> Bool {
        switch filterField {
        case .name: t.name.localizedCaseInsensitiveContains(searchText)
        case .category: t.category.localizedCaseInsensitiveContains(searchText)
        case .tag: t.tags.contains { $0.localizedCaseInsensitiveContains(searchText) }
        case .tracker: t.trackers.contains { $0.url.localizedCaseInsensitiveContains(searchText) }
        }
    }

    func count(for filter: StatusFilter) -> Int {
        torrents.filter { filter.matches($0) }.count
    }

    /// Distinct user categories, alphabetised, with their torrent counts.
    var categories: [(name: String, count: Int)] {
        let assigned = Set(torrents.map(\.category)).subtracting([""])
        let names = assigned.union(engine.allCategoryNames()).sorted()
        return names.map { name in (name, torrents.filter { $0.category == name }.count) }
    }

    var uncategorizedCount: Int { torrents.filter { $0.category.isEmpty }.count }

    private func matchesSidebar(_ t: Torrent) -> Bool {
        switch sidebarSelection ?? .status(.all) {
        case .status(let filter): filter.matches(t)
        case .categoryAll: true
        case .uncategorized: t.category.isEmpty
        case .category(let name): t.category == name
        case .tag(let name): t.tags.contains(name)
        case .tracker(let host): t.trackers.contains { Self.trackerHost($0.url) == host }
        }
    }

    /// Hostname of a tracker announce URL, used to group torrents by tracker in the sidebar.
    static func trackerHost(_ url: String) -> String? { URL(string: url)?.host }

    // MARK: - Actions (forwarded to the engine)

    func toggleFileSelection(_ fileID: TorrentFile.ID) {
        guard let id = selectedTorrent?.id else { return }
        engine.toggleFileSelection(torrentID: id, fileID: fileID)
    }

    func setAllFiles(selected: Bool) {
        guard let id = selectedTorrent?.id else { return }
        engine.setAllFiles(torrentID: id, selected: selected)
    }

    func setFilePriority(_ fileID: TorrentFile.ID, _ priority: FilePriority) {
        guard let id = selectedTorrent?.id else { return }
        engine.setFilePriority(torrentID: id, fileID: fileID, priority: priority)
    }

    func renameFile(_ fileID: TorrentFile.ID, newName: String) {
        guard let id = selectedTorrent?.id else { return }
        engine.renameFile(torrentID: id, fileID: fileID, newName: newName)
    }

    /// The on-disk location of a content item: the torrent's save path joined with the
    /// file's path inside the torrent.
    func filePath(_ file: TorrentFile) -> String? {
        guard let savePath = selectedTorrent?.savePath, !savePath.isEmpty else { return nil }
        return (savePath as NSString).appendingPathComponent(file.relativePath)
    }

    func addMagnet(_ uri: String) { engine.addMagnet(uri) }
    func addTorrent(_ source: String, isFile: Bool, options: AddOptions) { engine.addTorrent(source, isFile: isFile, options: options) }
    func inspect(_ source: String, isFile: Bool) -> AddInspection? { engine.inspect(source, isFile: isFile) }
    func mergeTrackers(_ id: Torrent.ID, trackers: [String]) { engine.mergeTrackers(id, trackers: trackers) }

    func pauseSelected() { selection.forEach { engine.pause($0) } }
    func resumeSelected() { selection.forEach { engine.resume($0) } }
    func removeSelected(deleteFiles: Bool) {
        let ids = selection
        ids.forEach { engine.remove($0, deleteFiles: deleteFiles) }
        selection.subtract(ids)
    }

    // Per-torrent actions (used by the context menu).
    func start(_ id: Torrent.ID) { engine.resume(id) }
    func stop(_ id: Torrent.ID) { engine.pause(id) }
    func forceStart(_ id: Torrent.ID) { engine.forceStart(id) }
    func forceRecheck(_ id: Torrent.ID) { engine.forceRecheck(id) }
    func forceReannounce(_ id: Torrent.ID) { engine.forceReannounce(id) }
    func remove(_ id: Torrent.ID, deleteFiles: Bool) { engine.remove(id, deleteFiles: deleteFiles) }
    func setLocation(_ id: Torrent.ID, path: String) { engine.setLocation(id, path: path) }
    func renameTorrent(_ id: Torrent.ID, name: String) { engine.renameTorrent(id, name: name) }
    func setSequential(_ id: Torrent.ID, enabled: Bool) { engine.setSequential(id, enabled: enabled) }
    func setDownloadLimit(_ id: Torrent.ID, kiB: Int) { engine.setDownloadLimit(id, bytesPerSecond: kiB * 1024) }
    func setUploadLimit(_ id: Torrent.ID, kiB: Int) { engine.setUploadLimit(id, bytesPerSecond: kiB * 1024) }
    func setRatioLimit(_ id: Torrent.ID, ratio: Double?) { engine.setRatioLimit(id, ratio: ratio) }
    func setSeedTimeLimit(_ id: Torrent.ID, minutes: Int?) { engine.setSeedTimeLimit(id, minutes: minutes) }
    func setFirstLastPiece(_ id: Torrent.ID, enabled: Bool) { engine.setFirstLastPiece(id, enabled: enabled) }
    @discardableResult func exportTorrent(_ id: Torrent.ID, to path: String) -> Bool { engine.exportTorrent(id, to: path) }
    func setCategoryPath(_ name: String, path: String) { engine.setCategoryPath(name, path: path) }
    func categoryPath(_ name: String) -> String? { engine.categoryPath(name) }
    func createCategory(_ name: String) { engine.createCategory(name) }
    func deleteCategory(_ name: String) {
        // The deleted row vanishes from the sidebar; if it was the active filter, fall back
        // to All so the list doesn't filter to an empty, unrecoverable state.
        if sidebarSelection == .category(name) { sidebarSelection = .status(.all) }
        engine.deleteCategory(name)
    }
    func queueMove(_ id: Torrent.ID, _ move: QueueMove) { engine.queueMove(id, move) }
    func setCategory(_ id: Torrent.ID, _ category: String) { engine.setCategory(id, category: category) }
    func setTags(_ id: Torrent.ID, _ tags: [String]) { engine.setTags(id, tags: tags) }
    func magnetLink(_ id: Torrent.ID) -> String? { engine.magnetLink(for: id) }
    func reloadSettings() { engine.reloadSettings() }

    func torrent(_ id: Torrent.ID) -> Torrent? { torrents.first { $0.id == id } }

    var categoryNames: [String] { categories.map(\.name) }
    var tagNames: [String] { Array(Set(torrents.flatMap(\.tags))).sorted() }
}

struct SpeedSample: Identifiable {
    let id = UUID()
    let secondsAgo: Int
    let download: Int64
    let upload: Int64
}
