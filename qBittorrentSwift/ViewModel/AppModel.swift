import AppKit
import Observation
import os

/// What the toolbar's "Filter by" popup matches the search text against.
enum FilterField: String, CaseIterable, Identifiable {
    case name = "Name"
    case category = "Category"
    case tag = "Tag"
    case tracker = "Tracker"

    var id: String { rawValue }
}

/// A dialog that acts on torrents. The menu bar, the toolbar and the context menu all ask for
/// these the same way; `TorrentPrompts` shows them.
enum TorrentPrompt: Equatable {
    case rename(Torrent.ID)
    case newCategory(for: Set<Torrent.ID>)   // empty = only create it
    case addTag(to: Set<Torrent.ID>)
    case addTracker(to: Torrent.ID)
    case editTracker(Torrent.ID, url: String)
    case editTrackers(Torrent.ID)            // all of them, as text
    case addWebSeeds(to: Torrent.ID)
    case editWebSeed(Torrent.ID, url: String)
    case addPeers(to: Torrent.ID)
    case comment(Torrent.ID)
    case renameFiles(Torrent.ID)
    case newTag
    case renameTag(String)
    case newSubcategory(of: String)
    case limits(Set<Torrent.ID>)
    // Folders on a remote server, which can only be typed.
    case location(Set<Torrent.ID>)
    case categoryPath(String)
    case categoryIcon(String)
    case poster(Torrent.ID)
    case remove(Set<Torrent.ID>)

    var asksForText: Bool {
        switch self {
        case .editTrackers, .renameFiles, .limits, .remove: false
        default: true
        }
    }
}

/// What the menus need to know about a group of torrents. Kept apart from `torrents`, which
/// changes every second, so an open menu isn't rebuilt under the pointer.
struct SelectionSummary: Equatable {
    var ids: Set<Torrent.ID> = []
    /// The first torrent in visible order. Single-target commands act on it, and the
    /// checkmarks show its state.
    var primary: Torrent.ID?
    var name = ""
    var size: Int64 = 0
    var category = ""
    var tags: [String] = []
    var isSequential = false
    var isFirstLastPiece = false
    var isSuperSeeding = false
    var isAutoManaged = false
    var usesDHT = true
    var usesPeX = true
    var usesLSD = true
    var isPrivate = false
    var mayHavePoster = false
    var isComplete = false
    var canStart = false
    var canStop = false

    var isEmpty: Bool { ids.isEmpty }
}

@MainActor
@Observable
final class AppModel {
    /// The app's one model. Under Xcode's preview harness a real libtorrent session throws an
    /// uncaught C++ exception, so previews get sample data. QBT_MOCK=1 does the same in a
    /// normal run, to try the interface without touching any real torrents.
    static let shared: AppModel = {
        _ = Setup.shared   // first, see there
        let model = AppModel(engine: AppFolders.usesSampleData ? MockTorrentEngine() : LibTorrentEngine())
        model.startServices()
        return model
    }()

    // One of each for the app, whichever computer's torrents a model holds.
    let logStore: LogStore
    let rss: RSSStore
    let search: SearchStore
    @ObservationIgnored private(set) lazy var web = WebInterface(model: self)

    private(set) var torrents: [Torrent] = []
    /// The speed graph's points. Only kept up to date for the period on screen.
    private(set) var speedHistory: [SpeedSample] = []
    var speedPeriod = SpeedPeriod(rawValue: UserDefaults.standard.integer(forKey: "speedPeriod")) ?? .minute {
        didSet {
            UserDefaults.standard.set(speedPeriod.rawValue, forKey: "speedPeriod")
            speedHistory = samples()
        }
    }
    private(set) var stats: SessionStats = .zero

    /// Multi-selection in the torrent table: ⌘-click / ⇧-click to extend, ⌘A to select all.
    var selection = Set<Torrent.ID>() {
        didSet { selectionChanged() }
    }
    @ObservationIgnored private var detailsShown: Torrent.ID?
    @ObservationIgnored private var isLoadingDetails = false
    @ObservationIgnored private var openedTogether: [URL] = []
    /// Opened before the server had answered: what came together stays together.
    private var waitingForServer: [[URL]] = []
    var waitingCount: Int { waitingForServer.joined().count }
    /// What is still being fetched for these torrents, like a torrent file from a web address.
    @ObservationIgnored private var fetches: [UUID: Task<Void, Never>] = [:]
    /// The window went to another computer's torrents, for good: coming back makes a new model.
    @ObservationIgnored private var hasLeft = false
    var sidebar = SidebarState() {
        didSet { listChanged() }
    }

    var searchText = "" {
        didSet {
            // The search is for torrents, so it goes from the Search and RSS pages to them.
            if !searchText.isEmpty, searchText != oldValue, sidebar.page != nil { sidebar.showAll() } else { listChanged() }
        }
    }
    var isSearching = false
    var fileFilterText = ""
    var filterField: FilterField = .name {
        didSet { listChanged() }
    }
    var filtersWithRegex = UserDefaults.standard.bool(forKey: "filterRegex") {
        didSet {
            UserDefaults.standard.set(filtersWithRegex, forKey: "filterRegex")
            listChanged()
        }
    }
    var selectedDetailTab = DetailTab(rawValue: UserDefaults.standard.string(forKey: "detailTab") ?? "") ?? .general {
        didSet { UserDefaults.standard.set(selectedDetailTab.rawValue, forKey: "detailTab") }
    }
    /// View > Show Details. When it is off, a click on a torrent doesn't open them either.
    private var showsDetailPanel = UserDefaults.standard.object(forKey: "showsDetailPanel") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showsDetailPanel, forKey: "showsDetailPanel") }
    }
    /// Closed with their arrow or a drag, until the next click on a torrent.
    private var closedDetails = false
    var torrentSort = [KeyPathComparator(\Torrent.name)] {
        didSet { sortTorrents(); listChanged() }
    }
    /// The order that the last look of the list replaced, because it has no such column, and what came instead.
    @ObservationIgnored private var replacedSort: (old: [KeyPathComparator<Torrent>], new: [KeyPathComparator<Torrent>])?

    /// Keeps the order when the look of the list changes, and gives the old one back on the way back.
    func adaptSort(to look: TableLook) {
        if let replaced = replacedSort, replaced.new == torrentSort, look.adapted(replaced.old) == replaced.old {
            torrentSort = replaced.old
            replacedSort = nil
            return
        }
        let adapted = look.adapted(torrentSort)
        guard adapted != torrentSort else { return }
        replacedSort = (torrentSort, adapted)
        torrentSort = adapted
    }

    /// View > Group By, for the list. The groups that are closed stay closed until the app quits.
    var grouping = TorrentGrouping(rawValue: UserDefaults.standard.string(forKey: "torrentGrouping") ?? "") ?? .none {
        didSet {
            UserDefaults.standard.set(grouping.rawValue, forKey: "torrentGrouping")
            if grouping != .none { UserDefaults.standard.set(grouping.rawValue, forKey: "lastTorrentGrouping") }
            listChanged()
        }
    }
    var closedGroups: Set<TorrentGroup.ID> = [] {
        didSet { selectionChanged() }
    }
    var usesGroups: Bool {
        get { grouping != .none }
        set { grouping = newValue ? TorrentGrouping(rawValue: UserDefaults.standard.string(forKey: "lastTorrentGrouping") ?? "") ?? .status : .none }
    }

    /// Throttle toggle (qBittorrent's "alternative speed limits"). Persisted so it survives
    /// relaunch; flipping it re-applies the session's rate limits immediately.
    var alternativeSpeedLimits = UserDefaults.standard.bool(forKey: "useAltSpeedLimits") {
        didSet {
            if let remote { remote.setAlternativeLimits(alternativeSpeedLimits); return }
            UserDefaults.standard.set(alternativeSpeedLimits, forKey: "useAltSpeedLimits")
            slowUntil = nil
            engine.reloadSettings()
        }
    }

    /// The torrents the list shows, in its order, and the same ones in groups. Worked out once for
    /// every change and not each time a view asks: with thousands of torrents that is slow.
    private(set) var filteredTorrents: [Torrent] = []
    /// "19 torrents, 2 downloading", for under the title. During a search it begins with "Searching for".
    private(set) var listFacts = ""
    private(set) var torrentGroups: [TorrentGroup] = []
    @ObservationIgnored private var sortedTorrents: [Torrent] = []
    @ObservationIgnored private var order = TorrentOrder()

    /// When the alternative limits go off again by themselves. Only a shortcut sets it.
    private(set) var slowUntil = UserDefaults.standard.object(forKey: "altSpeedUntil") as? Date {
        didSet { UserDefaults.standard.set(slowUntil, forKey: "altSpeedUntil") }
    }

    /// What Quick Look shows, and all it can go through.
    var previewed: URL?
    var previews: [URL] = []

    /// The engine has said once what it has.
    @ObservationIgnored private(set) var isLoaded = false

    // Kept as stored values and only replaced when they really change (see SelectionSummary).
    private(set) var counts = SidebarCounts()
    private(set) var selectionSummary = SelectionSummary()
    private(set) var categoryNames: [String] = []
    /// Where the torrents of each category go. Only for this Mac.
    private(set) var categoryFolders: [String: String] = [:]
    private(set) var tagNames: [String] = []

    /// Space left on the disk downloads go to.
    private(set) var freeDiskSpace: Int64?

    // Dialogs. A duplicate is asked about before the next torrent in the queue is shown.
    var prompt: TorrentPrompt?
    /// One after the other: news doesn't take the place of an older message. nil closes the one on screen.
    var message: AppMessage? {
        get { messages.first }
        set {
            guard let new = newValue else { if !messages.isEmpty { messages.removeFirst() }; return }
            if !messages.contains(where: { ($0.title, $0.item, $0.text) == (new.title, new.item, new.text) }) { messages.append(new) }
        }
    }
    private var messages: [AppMessage] = []
    var showsImport = false
    var showsLinks = false
    private(set) var addQueue: [AddRequest] = []
    private(set) var alreadyInList: AlreadyInList?
    /// Counts up when the list should scroll to the selected torrent.
    private(set) var revealCount = 0

    /// What was just removed and can still come back.
    private(set) var removal: Removal?
    @ObservationIgnored private var removalTimer: Task<Void, Never>?
    /// Not shown although the engine may still have them: `removal`, and what is on its way out.
    @ObservationIgnored private var leaving: Set<Torrent.ID> = []

    /// Everything on hold, whatever each torrent's own state is.
    var isSessionPaused = false {
        didSet {
            engine.setSessionPaused(isSessionPaused)
            log(isSessionPaused ? "The session is paused." : "The session goes on.")
        }
    }
    /// Not kept between launches: a Mac that shuts down should be a fresh decision each time.
    var whenDone = WhenDone.nothing
    /// Seconds until `whenDone` happens; nil when nothing is about to.
    private(set) var whenDoneCountdown: Int?
    private(set) var isLocked = false

    @ObservationIgnored let engine: TorrentEngine
    /// The same engine when the torrents are on another computer, nil for this Mac's own.
    @ObservationIgnored let remote: RemoteEngine?
    private(set) var connection = RemoteEngine.Status.connected
    var isRemote: Bool { remote != nil }
    @ObservationIgnored private var lastSample = Date.now
    @ObservationIgnored private var recorder = SpeedRecorder()
    @ObservationIgnored private let watcher = FolderWatcher()
    /// Torrents whose actions wait until the engine shows them in their final state.
    @ObservationIgnored private var justAdded: Set<String> = []
    @ObservationIgnored private var justFinished: [String: Int] = [:]
    /// Folders that finished downloads couldn't be moved to, and that was said.
    @ObservationIgnored private var unreachableFolders: Set<String> = []
    @ObservationIgnored private let system = SystemIntegration()
    @ObservationIgnored private var updates = 0
    @ObservationIgnored private var recordedAt = ContinuousClock.now - .seconds(1)
    @ObservationIgnored private var scheduleWasActive: Bool?

    // Status-bar conveniences kept stable so views don't change with the engine swap.
    var dhtNodes: Int { stats.dhtNodes }
    var globalDownSpeed: Int64 { stats.downloadSpeed }
    var globalDownSession: Int64 { stats.downloadSession }
    var globalUpSpeed: Int64 { stats.uploadSpeed }
    var globalUpSession: Int64 { stats.uploadSession }

    init(engine: TorrentEngine = MockTorrentEngine()) {
        self.engine = engine
        remote = nil
        logStore = LogStore()
        rss = RSSStore()
        search = SearchStore()
        attach()
        rss.download = { [weak self] source, options in self?.add(source, options: options) }
        search.log = { [weak self] message, level in self?.log(message, level) }
        rss.log = { [weak self] message, level in self?.log(message, level) }
        isLocked = Self.isLockSet && TorrentSettings.flag("lockAtLaunch", false)
        engine.start()
        if let tab = ProcessInfo.processInfo.environment["QBT_TAB"], let parsed = DetailTab(rawValue: tab) {
            selectedDetailTab = parsed
        }
    }

    /// The torrents of another computer. This Mac's own go on in `local`, with everything that
    /// belongs to them: RSS, watched folders, automation and web access.
    init(remote: RemoteEngine, local: AppModel) {
        engine = remote
        self.remote = remote
        logStore = local.logStore
        rss = local.rss
        search = local.search
        connection = .connecting
        alternativeSpeedLimits = false
        attach()
        remote.onFailure = { [weak self] text, wasSent in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.log(text, .warning)
                // Only what never reached the server can be sent again without doing it twice.
                self.message = AppMessage(title: "That didn\u{2019}t work on \(remote.server.displayName)", text: text,
                                          action: wasSent ? nil : .init(label: "Try Again") { [weak remote] in remote?.sendAgain() })
                // A removal may not have worked, so show again what the server still has.
                self.leaving = self.removal?.torrents ?? []
            }
        }
        remote.start()
    }

    private func attach() {
        engine.onChange = { [weak self] in
            // The engine promises to call this on the main thread.
            MainActor.assumeIsolated { self?.engineChanged() }
        }
        engine.onEvents = { [weak self] events in
            MainActor.assumeIsolated { self?.handle(events) }
        }
        (engine as? LibTorrentEngine)?.isFinishing = { [weak self] hash in
            MainActor.assumeIsolated { self?.justFinished[hash] != nil || Automation.isBusy(with: hash) }
        }
    }

    /// What only the app itself does, not a preview or a test with its own model.
    private func startServices() {
        log("SwiftTorrent \(AppFolders.version) started, with libtorrent \(LTEngineBridge.libtorrentVersion()).")
        CountryLookup.shared.prepare()
        fetchExtraTrackers()
        guard !AppFolders.usesSampleData else { return }
        web.reload()
        EmbeddedTracker.reload()
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
            MainActor.assumeIsolated { AppModel.shared.everyFewSeconds() }
        }
    }

    private func everyFewSeconds() {
        watcher.check { [self] file, folder in addWatched(file, folder) }
        rss.refreshIfDue()
    }

    private func samples() -> [SpeedSample] {
        AppFolders.usesSampleData && !isRemote ? engine.speedHistory : recorder.samples(speedPeriod)
    }

    private func engineChanged() {
        if !QuietHeader.isHeld { showTorrents() }
        PosterStore.shared.update(torrents)
        stats = engine.stats
        if !unreachableFolders.isEmpty { unreachableFolders.formIntersection(engine.torrents.filter(\.couldNotMove).map(\.finalPath)) }
        // A change by hand comes in between, and isn't one of the seconds that are counted.
        let isNewSecond = recordedAt.duration(to: .now) > .milliseconds(800)
        if let remote {
            remoteChanged(remote)
        } else if isNewSecond {
            recorder.add(download: stats.downloadSpeed, upload: stats.uploadSpeed)
            recordedAt = .now
        }
        if selectedDetailTab == .speed && (updates % speedPeriod.step == 0 || speedHistory.isEmpty) { speedHistory = samples() }

        var categories = Set(torrents.map(\.category)).subtracting([""]).union(engine.allCategoryNames())
        if usesSubcategories {
            // "Films/Old" also makes "Films", even when nothing is in it.
            for name in categories {
                var parent = name[...]
                while let slash = parent.lastIndex(of: "/") { parent = parent[..<slash]; categories.insert(String(parent)) }
            }
        }
        let sortedCategories = categories.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        if sortedCategories != categoryNames { categoryNames = sortedCategories }
        let tags = Set(torrents.flatMap(\.tags)).union(engine.allTagNames()).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        if tags != tagNames { tagNames = tags }

        isLoaded = true
        guard !isRemote else { updates += 1; return }
        let folders = Dictionary(uniqueKeysWithValues: categoryNames.map { ($0, engine.folder(forCategory: $0)) })
        if folders != categoryFolders { categoryFolders = folders }
        if let slowUntil, slowUntil <= .now { alternativeSpeedLimits = false }
        applyAltSpeedSchedule()
        // They would see the torrents as they were. What waits for them waits a little longer.
        if !QuietHeader.isHeld { runPendingActions(isNewSecond: isNewSecond) }
        system.update(torrents: torrents, stats: stats)
        if updates % 10 == 0 { updateFreeDiskSpace() }
        if updates % 5 == 0 { SpotlightIndex.shared.update(torrents) }
        updates += 1
    }

    private func showTorrents() {
        let all = engine.torrents
        if !leaving.isEmpty { leaving.formIntersection(all.map(\.id)) }
        torrents = leaving.isEmpty ? all : all.filter { !leaving.contains($0.id) }
        sortTorrents()
        listChanged()
        let counts = SidebarCounts(torrents, nestsCategories: usesSubcategories)
        if counts != self.counts { self.counts = counts }
    }

    private func remoteChanged(_ remote: RemoteEngine) {
        if connection != remote.status {
            switch remote.status {
            case .connected:
                log("Connected to \(remote.server.displayName), qBittorrent \(remote.version).", .info)
                Servers.shared.found(remote.kind, for: remote.server)
            case .failed(let error): log("No connection to \(remote.server.displayName). \(error.localizedDescription)", .warning)
            case .connecting: break
            }
            connection = remote.status
            if connection == .connected, !waitingForServer.isEmpty {
                let groups = waitingForServer
                waitingForServer = []
                groups.forEach { open($0) }
            }
        }
        if alternativeSpeedLimits != remote.usesAlternativeLimits { alternativeSpeedLimits = remote.usesAlternativeLimits }
        if freeDiskSpace != remote.freeSpace { freeDiskSpace = remote.freeSpace }
        // The graph counts in seconds, and the server isn't asked exactly once in each.
        let seconds = min(Int(Date.now.timeIntervalSince(lastSample)), 60)
        guard seconds > 0 else { return }
        lastSample = lastSample.addingTimeInterval(TimeInterval(seconds))
        if Date.now.timeIntervalSince(lastSample) > 60 { lastSample = .now }
        for _ in 0..<seconds { recorder.add(download: stats.downloadSpeed, upload: stats.uploadSpeed) }
    }

    var usesSubcategories: Bool { remote?.usesSubcategories ?? TorrentSettings.useSubcategories }

    /// What a new torrent gets when no dialog asks.
    var addDefaults: AddOptions { remote?.addDefaults ?? .defaults }

    private func sortTorrents() { sortedTorrents = order.sorted(torrents, by: torrentSort) }

    /// The torrents, or what the list shows of them, changed.
    private func listChanged() {
        filteredTorrents = filtered()
        let facts = facts(of: filteredTorrents)
        if facts != listFacts { listFacts = facts }
        torrentGroups = usesGroups ? grouping.groups(of: filteredTorrents) : []
        selectionChanged()
    }

    private func facts(of torrents: [Torrent]) -> String {
        let count = torrents.count == 1 ? "1 torrent" : "\(torrents.count.formatted()) torrents"
        if !searchText.isEmpty, sidebar.page == nil { return "Searching for \u{201C}\(searchText)\u{201D}, \(count)" }
        guard !torrents.isEmpty else { return "" }
        let moving = torrents.count { $0.state == .downloading }
        return moving > 0 ? "\(count), \(moving.formatted()) downloading" : count
    }

    private func selectionChanged() {
        let shown = selectedTorrent?.id
        engine.setDetailFocus(shown)
        let summary = summary(of: selection)
        if summary != selectionSummary { selectionSummary = summary }
        if shown != detailsShown {
            detailsShown = shown
            loadDetails()
        }
    }

    /// The engine's next poll can be a second away, and the list of files would be empty until then.
    private func loadDetails() {
        guard let id = detailsShown else { return }
        // A server can be slow, so there the next torrent stops the one before.
        if isRemote { return engine.loadDetails(id) { [weak self] in self?.showDetails() } }
        // Here one at a time, for who runs through the list with the arrow keys.
        guard !isLoadingDetails else { return }
        isLoadingDetails = true
        engine.loadDetails(id) { [weak self] in
            guard let self else { return }
            isLoadingDetails = false
            showDetails()
            if detailsShown != id { loadDetails() }
        }
    }

    /// Not while a column is dragged, see `QuietHeader.isHeld`. The next poll brings them then.
    private func showDetails() { if !QuietHeader.isHeld { showTorrents() } }

    /// Like qBittorrent, the scheduler acts when a period begins or ends. Between those times
    /// the turtle button still works by hand.
    private func applyAltSpeedSchedule() {
        guard let schedule = TorrentSettings.altSpeedSchedule else { scheduleWasActive = nil; return }
        let active = schedule.isActive(at: .now)
        guard active != scheduleWasActive else { return }
        scheduleWasActive = active
        if alternativeSpeedLimits != active { alternativeSpeedLimits = active }
    }

    func slowDown(until end: Date?) {
        alternativeSpeedLimits = true
        slowUntil = end
    }

    private func updateFreeDiskSpace() {
        // The download folder may not exist yet; its nearest parent is on the same disk.
        var url = URL(fileURLWithPath: TorrentSettings.downloadPath)
        while !FileManager.default.fileExists(atPath: url.path), url.path != "/" { url.deleteLastPathComponent() }
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        freeDiskSpace = values?.volumeAvailableCapacityForImportantUsage
    }

    // MARK: - Derived collections

    /// Describes the torrents a command should act on. Only the ones on screen count: a row
    /// hidden by the sidebar, the search or a closed group must not be removed by a command given to the list.
    func summary(of ids: Set<Torrent.ID>) -> SelectionSummary {
        guard !ids.isEmpty else { return SelectionSummary() }
        let visible = listedTorrents.filter { ids.contains($0.id) }
        guard let primary = visible.first else { return SelectionSummary() }
        return SelectionSummary(ids: Set(visible.map(\.id)), primary: primary.id, name: primary.name,
                                size: visible.reduce(0) { $0 + $1.selectedSize }, category: primary.category, tags: primary.tags,
                                isSequential: primary.sequential, isFirstLastPiece: primary.firstLastPiece,
                                isSuperSeeding: primary.superSeeding, isAutoManaged: primary.isAutoManaged,
                                usesDHT: primary.usesDHT, usesPeX: primary.usesPeX, usesLSD: primary.usesLSD,
                                isPrivate: primary.isPrivate, mayHavePoster: PosterStore.shared.isOn && PosterStore.maySend(primary), isComplete: primary.progress >= 1,
                                canStart: visible.contains { $0.state.isPaused },
                                canStop: visible.contains { !$0.state.isPaused })
    }

    /// The torrent whose details fill the bottom panel: the first selected one in visible order.
    var selectedTorrent: Torrent? {
        selection.isEmpty ? nil : listedTorrents.first { selection.contains($0.id) }
    }

    /// The details open with a click on a torrent, and close when none is selected.
    var isDetailPanelOpen: Bool { showsDetails && !selectionSummary.isEmpty }

    /// For the menu, which turns them off for good.
    var showsDetails: Bool {
        get { showsDetailPanel && !closedDetails }
        set {
            showsDetailPanel = newValue
            closedDetails = false
        }
    }

    /// For the pane itself, which only closes.
    var isDetailPaneUp: Bool {
        get { showsDetails }
        set { if newValue { showsDetails = true } else { closedDetails = true } }
    }

    /// Also on the row that was selected already.
    func torrentClicked() { if closedDetails { closedDetails = false } }

    /// In the order of the list, also when the sidebar or the search hides them.
    func torrents(_ ids: Set<Torrent.ID>) -> [Torrent] { torrents.isEmpty ? [] : sortedTorrents.filter { ids.contains($0.id) } }

    /// The torrents whose rows are there, from top to bottom. The posters have no groups.
    private var listedTorrents: [Torrent] { showsGroups ? open(torrentGroups) : filteredTorrents }
    private var showsGroups: Bool { usesGroups && ListStyle.current == .list }

    /// Without the ones in closed groups.
    private func open(_ groups: [TorrentGroup]) -> [Torrent] { groups.filter { !closedGroups.contains($0.id) }.flatMap(\.torrents) }

    private func filtered() -> [Torrent] {
        let torrents = sidebarTorrents
        guard !searchText.isEmpty else { return torrents }
        let matchesText = textMatcher()
        return torrents.filter { matchesSearch($0, matchesText) }
    }

    private var sidebarTorrents: [Torrent] {
        guard sidebar.page == nil else { return [] }
        let filters = sidebar.active
        return filters.isEmpty ? sortedTorrents : sortedTorrents.filter { torrent in filters.allSatisfy { matches(torrent, $0) } }
    }

    /// The toolbar's search box, matched against the field chosen in the "Filter by" menu.
    private func matchesSearch(_ t: Torrent, _ matches: (String) -> Bool) -> Bool {
        switch filterField {
        case .name: matches(t.name)
        case .category: matches(t.category)
        case .tag: t.tags.contains(where: matches)
        case .tracker: t.trackers.contains { matches($0.url) }
        }
    }

    /// Every character keeps its place.
    nonisolated private static func plain(_ text: String) -> String { String(text.map { "._-".contains($0) ? " " : $0 }) }

    private func textMatcher() -> (String) -> Bool {
        let text = searchText
        guard filtersWithRegex else {
            // "rick and" also finds "Rick.and.Morty".
            let words = text.contains(" ") ? Self.plain(text.trimmingCharacters(in: .whitespaces)) : nil
            return { name in
                name.localizedCaseInsensitiveContains(text) || words.map { Self.plain(name).localizedCaseInsensitiveContains($0) } == true
            }
        }
        // Half-typed expressions are often invalid. They match nothing rather than everything.
        guard let regex = try? NSRegularExpression(pattern: text, options: .caseInsensitive) else { return { _ in false } }
        return { regex.firstMatch(in: $0, range: NSRange($0.startIndex..., in: $0)) != nil }
    }

    /// Whether a torrent belongs to a sidebar row.
    func matches(_ t: Torrent, _ selection: SidebarSelection) -> Bool {
        switch selection {
        case .status(let filter): filter.matches(t)
        case .uncategorized: t.category.isEmpty
        case .category(let name):
            t.category == name || (usesSubcategories && t.category.hasPrefix(name + "/"))
        case .tag(let name): t.tags.contains(name)
        case .tracker(let host): t.trackers.contains { Self.trackerHost($0.url) == host }
        case .untagged: t.tags.isEmpty
        case .trackerless: !t.trackers.contains { !$0.isPeerSource }
        case .trackerError: t.trackers.contains { !$0.isPeerSource && $0.status == .notWorking }
        case .search, .rss: false
        }
    }

    /// Hostname of a tracker announce URL, used to group torrents by tracker in the sidebar.
    /// The same few addresses come back for every torrent, so each is only taken apart once.
    nonisolated static func trackerHost(_ url: String) -> String? {
        hosts.withLock { hosts in
            if let known = hosts[url] { return known }
            let host = URL(string: url)?.host
            hosts[url] = .some(host)
            return host
        }
    }
    nonisolated private static let hosts = OSAllocatedUnfairLock<[String: String?]>(initialState: [:])

    // MARK: - Actions (forwarded to the engine)

    func toggleFileSelection(_ fileID: TorrentFile.ID) {
        guard let id = selectedTorrent?.id else { return }
        engine.toggleFileSelection(torrentID: id, fileID: fileID)
    }

    func setAllFiles(selected: Bool) {
        guard let id = selectedTorrent?.id else { return }
        engine.setAllFiles(torrentID: id, selected: selected)
    }

    func setFilePriority(_ fileIDs: [TorrentFile.ID], _ priority: FilePriority) {
        guard let id = selectedTorrent?.id else { return }
        engine.setFilePriority(torrentID: id, fileIDs: fileIDs, priority: priority)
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

    // MARK: - Adding

    /// Everything that brings torrents in (menu, drop, paste, Finder, a browser) comes through
    /// here: files, magnet links and web addresses of .torrent files.
    @discardableResult
    func open(_ urls: [URL]) -> Bool {
        let usable = urls.filter { url in
            url.isFileURL ? url.pathExtension.lowercased() == "torrent"
                : ["magnet", "http", "https"].contains(url.scheme?.lowercased() ?? "")
        }
        // Before it has answered, the server's own defaults aren't known.
        if let remote, !hasLeft, connection == .connecting || connection != .connected && !remote.knowsDefaults {
            let new = usable.filter { url in !waitingForServer.joined().contains(url) }
            if !new.isEmpty { waitingForServer.append(new) }
            return !usable.isEmpty
        }
        // Several at once are added with the defaults instead of a dialog for each.
        let askFirst = usable.count == 1 && TorrentSettings.showAddDialog
        for url in usable {
            open(url.isFileURL ? url.path : url.absoluteString, isFile: url.isFileURL, options: askFirst ? nil : addDefaults)
        }
        return !usable.isEmpty
    }

    /// Files opened at once in Finder come in two parts. Together they are several, so without a dialog.
    func openTogether(_ urls: [URL]) {
        let isWaiting = !openedTogether.isEmpty
        openedTogether += urls
        guard !isWaiting else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [self] in
            let urls = openedTogether
            openedTogether = []
            open(urls)
        }
    }

    /// Adds without a dialog: for the rules, the search and the web interface.
    func add(_ source: String, isFile: Bool = false, options: AddOptions) { open(source, isFile: isFile, options: options) }

    /// A shortcut can't show the dialogs that `checked` does, so it hears what is wrong instead.
    func checkForShortcuts(_ source: String, isFile: Bool) throws {
        guard let inspection = inspect(source, isFile: isFile) else { throw isFile ? ShortcutError.notATorrent : .noLink }
        if let id = inspection.existingID { throw ShortcutError.alreadyInList(torrent(id)?.name ?? inspection.name) }
    }

    /// nil options = show the dialog.
    private func open(_ source: String, isFile: Bool, options: AddOptions?) {
        if !isFile, Self.isWebAddress(source) { download(source, options: options); return }
        guard let inspection = checked(source, isFile: isFile) else { return }
        if let options {
            add(source, isFile: isFile, options: options, inspection)
        } else if hasLeft, let shown = Servers.shared.current.remote, shown.server.id == remote?.server.id {
            // The server was only edited, or chosen again.
            Servers.shared.current.open([isFile ? URL(fileURLWithPath: source) : URL(string: source)].compactMap { $0 })
        } else if hasLeft {
            // The dialog belongs to a window that is gone, and the one on screen has other torrents.
            tell(AppMessage(title: "The torrent wasn\u{2019}t added", item: inspection.name,
                text: "The window went to other torrents before the file was here. Go back to \(remote?.server.displayName ?? "This Mac") and add it again."))
        } else {
            addQueue.append(isFile ? AddRequest(filePath: source) : AddRequest(magnet: source))
        }
    }

    private func add(_ source: String, isFile: Bool, options: AddOptions, _ inspection: AddInspection) {
        engine.addTorrent(source, isFile: isFile, options: options)
        system.torrentAdded()
        // The server may still refuse it, and then the file is needed.
        guard !isRemote else { return }
        // Files this app downloaded itself are in a temporary folder and go away anyway.
        if isFile, TorrentSettings.deleteTorrentAfterAdding, !source.hasPrefix(FileManager.default.temporaryDirectory.path) {
            try? FileManager.default.trashItem(at: URL(fileURLWithPath: source), resultingItemURL: nil)
        }
    }

    /// The Add dialog's Add button.
    func finish(_ request: AddRequest, source: String, isFile: Bool, options: AddOptions) {
        cancel(request)
        if !isFile, Self.isWebAddress(source) { download(source, options: nil); return }
        guard let inspection = checked(source, isFile: isFile) else { return }
        add(source, isFile: isFile, options: options, inspection)
    }

    func cancel(_ request: AddRequest) { addQueue.removeAll { $0.id == request.id } }

    func addLink() { showsLinks = true }

    /// One link per line: magnet links, addresses of torrent files, or bare info hashes.
    static func links(in text: String) -> [URL] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            let line = line.trimmingCharacters(in: .whitespaces)
            if line.lowercased().hasPrefix("magnet:") || isWebAddress(line) { return URL(string: line) }
            let isHex = line.allSatisfy(\.isHexDigit)
            if isHex && line.count == 40 || line.count == 32 && line.range(of: "^[A-Za-z2-7]+$", options: .regularExpression) != nil {
                return URL(string: "magnet:?xt=urn:btih:\(line)")
            }
            return isHex && line.count == 64 ? URL(string: "magnet:?xt=urn:btmh:1220\(line)") : nil
        }
    }

    func chooseTorrentFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.torrent]
        if panel.runModal() == .OK { open(panel.urls) }
    }

    /// ⌘V in the list: add the links on the clipboard.
    func paste() { open(Self.links(in: NSPasteboard.general.string(forType: .string) ?? "")) }

    /// Closes the dialog about torrents that were added again. Cancel leaves everything as it was.
    func finishAlreadyInList(_ answer: AlreadyInListSheet.Answer) {
        guard let found = alreadyInList else { return }
        alreadyInList = nil
        guard case .show(let addsTrackers) = answer else { return }
        if addsTrackers {
            for item in found.items where !item.newTrackers.isEmpty { engine.mergeTrackers(item.id, trackers: item.newTrackers) }
        }
        reveal(Set(found.items.map(\.id)))
    }

    /// Selects torrents in the list. The filters only go when they hide one of them.
    func reveal(_ ids: Set<Torrent.ID>) {
        let ids = ids.intersection(torrents.map(\.id))
        guard !ids.isEmpty else { return }
        if sidebar.page != nil || !ids.isSubset(of: filteredTorrents.map(\.id)) {
            sidebar.showAll()
            searchText = ""
        }
        if !closedGroups.isEmpty {
            closedGroups.subtract(torrentGroups.filter { $0.torrents.contains { ids.contains($0.id) } }.map(\.id))
        }
        selection = ids
        revealCount += 1
    }

    private func addWatched(_ file: URL, _ folder: WatchedFolder) -> Bool {
        var options = AddOptions.defaults
        if !folder.category.isEmpty { options.category = folder.category }
        if !folder.savePath.isEmpty { options.savePath = folder.savePath; options.isAutoManaged = false }
        let sources: [(String, Bool)] = file.pathExtension.lowercased() == "magnet"
            ? Self.links(in: (try? String(contentsOf: file, encoding: .utf8)) ?? "").map { ($0.absoluteString, false) }
            : [(file.path, true)]
        var added = false
        for (source, isFile) in sources {
            guard let inspection = inspect(source, isFile: isFile) else { continue }
            if inspection.existingID == nil { engine.addTorrent(source, isFile: isFile, options: options) }
            added = true
        }
        if !added { log("\u{201C}\(file.lastPathComponent)\u{201D} in a watched folder isn\u{2019}t a valid torrent.", .warning) }
        return added
    }

    /// nil when there is nothing to add: the source is unreadable (says so) or the torrent is
    /// already in the list (says so, and offers to add new trackers).
    private func checked(_ source: String, isFile: Bool) -> AddInspection? {
        guard let inspection = inspect(source, isFile: isFile) else {
            tell(isFile
                ? AppMessage(title: "This isn\u{2019}t a torrent file", item: (source as NSString).lastPathComponent, text: "It is empty or damaged. Download it again and add it once more.")
                : AppMessage(title: "This isn\u{2019}t a magnet link", text: "A part of it is missing. Copy the whole link and add it once more."))
            return nil
        }
        if let existing = inspection.existingID {
            // From the engine, because the list can be a moment behind.
            guard let torrent = engine.torrents.first(where: { $0.id == existing }) else { return nil }
            let choice = TorrentSettings.number("mergeTrackers", 0)
            if choice == 1 {
                if !torrent.isPrivate { engine.mergeTrackers(existing, trackers: inspection.trackers) }
            } else if choice == 2 || hasLeft {
                tell(AppMessage(title: "This torrent is already in the list", item: torrent.name, text: "Nothing was changed."))
            } else {
                var found = alreadyInList ?? AlreadyInList()
                found.add(torrent, trackers: inspection.trackers)
                alreadyInList = found
            }
            return nil
        }
        return inspection
    }

    static func isWebAddress(_ text: String) -> Bool {
        let text = text.lowercased()
        return text.hasPrefix("http://") || text.hasPrefix("https://")
    }

    /// Fetches a .torrent file from the web, then carries on as if it had been opened from disk.
    private func download(_ address: String, options: AddOptions?) {
        guard let url = URL(string: address) else { message = AppMessage(title: "This isn\u{2019}t an address", item: address, text: "Copy the whole address and add it once more."); return }
        fetch { [self] in
            do {
                let (data, response) = try await ProxyConfiguration.session(for: \.forGeneral).data(from: url)
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    downloadFailed(address, options, "The site answered with error \(http.statusCode).")
                    return
                }
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let name = (response.suggestedFilename as NSString?)?.deletingPathExtension ?? "download"
                let file = folder.appendingPathComponent(name).appendingPathExtension("torrent")
                try data.write(to: file)
                open(file.path, isFile: true, options: options)
            } catch {
                downloadFailed(address, options, error.localizedDescription)
            }
        }
    }

    /// Work that ends with a torrent to add. A server's connection stays open for it, see `leave()`.
    func fetch(_ work: @escaping @MainActor () async -> Void) {
        let id = UUID()
        fetches[id] = Task { @MainActor in
            await work()
            fetches[id] = nil
        }
    }

    /// Late news of a server that the window has left goes to the window as it is now.
    func tell(_ news: AppMessage) { if hasLeft { Servers.shared.current.message = news } else { message = news } }

    /// The window goes to another computer's torrents. What was asked for still reaches the server.
    /// - Returns: what was opened but never got to the server.
    func leave() -> [[URL]] {
        finishRemoval()
        guard let remote else { return [] }
        let asked = addQueue.compactMap { request in request.filePath.map { [URL(fileURLWithPath: $0)] } ?? URL(string: request.magnet).map { [$0] } }
        let left = (waitingForServer + [openedTogether] + asked).filter { !$0.isEmpty }
        waitingForServer = []
        openedTogether = []
        addQueue = []
        hasLeft = true
        remote.stop { [self] in while let next = fetches.values.first { await next.value } }
        let name = remote.server.displayName
        remote.onFailure = { [self] text, _ in
            MainActor.assumeIsolated {
                logStore.add("\(name): \(text)", .warning)
                tell(AppMessage(title: "That didn\u{2019}t work on \(name)", text: text))
            }
        }
        return left
    }

    /// These were meant for another computer, so nothing is added here without a yes.
    func offer(_ groups: [[URL]], meantFor name: String) {
        let urls = Array(groups.joined())
        guard let first = urls.first else { return }
        let title = first.isFileURL ? first.lastPathComponent : inspect(first.absoluteString, isFile: false)?.name ?? first.absoluteString
        message = AppMessage(title: urls.count == 1 ? "The torrent wasn\u{2019}t added" : "\(urls.count) torrents weren\u{2019}t added", item: urls.count == 1 ? title : "",
                             text: "\u{201C}\(name)\u{201D} didn\u{2019}t get \(urls.count == 1 ? "it" : "them") before you switched to \u{201C}\(remote?.server.displayName ?? "This Mac")\u{201D}.",
                             action: .init(label: "Add Here") { [weak self] in groups.forEach { self?.open($0) } })
    }

    private func downloadFailed(_ address: String, _ options: AddOptions?, _ reason: String) {
        tell(AppMessage(title: "The torrent file couldn\u{2019}t be downloaded", item: address, text: reason,
                        action: hasLeft ? nil : .init(label: "Try Again") { [weak self] in self?.download(address, options: options) }))
    }

    // MARK: - Importing from qBittorrent

    func isInList(_ entry: QBittorrentLibrary.Entry) -> Bool {
        torrents.contains { $0.infoHashV1 == entry.id || (!$0.infoHashV2.isEmpty && $0.infoHashV2.hasPrefix(entry.id)) }
    }

    /// Without what is here already. Settings always stay, they may differ.
    func missing(from library: QBittorrentLibrary) -> QBittorrentLibrary {
        var library = library
        library.entries.removeAll(where: isInList)
        library.categories = library.categories.filter { !categoryNames.contains($0.key) }
        library.tags.removeAll(where: tagNames.contains)
        library.plugins.removeAll(where: search.isInstalled)
        return library
    }

    func importLibrary(_ library: QBittorrentLibrary, parts: Set<QBittorrentLibrary.Part>, startRunning: Bool) {
        // Settings first, so the torrents start under the right limits, and only through the right connection.
        if parts.contains(.settings) {
            for (key, value) in library.settings.flatMap({ Array($0.values) }) {
                switch key {
                case "useAltSpeedLimits": if let isOn = value as? Bool { alternativeSpeedLimits = isOn }
                case "bannedPeers": UserDefaults.standard.set(Set(TorrentSettings.bannedPeers + (value as? String ?? "").components(separatedBy: "\n")).sorted().joined(separator: "\n"), forKey: key)
                default: UserDefaults.standard.set(value, forKey: key)
                }
            }
            engine.reloadSettings()
            fetchExtraTrackers()
            if let folder = library.feedsFolder { rss.importFromQBittorrent(folder, rulesOff: true) }
        }
        if parts.contains(.plugins) { search.bring(library.plugins, disabled: library.disabledPlugins) }
        var entries = parts.contains(.torrents) ? library.entries : []
        let bringsCategories = parts.contains(.categories)
        if !bringsCategories {
            for index in entries.indices { entries[index].category = ""; entries[index].tags = [] }
        }
        engine.importTorrents(entries, categories: bringsCategories ? library.categories : [:], tags: bringsCategories ? library.tags : [], startRunning: startRunning)
        sidebar.showAll()
        showsImport = false
    }

    func inspect(_ source: String, isFile: Bool) -> AddInspection? {
        guard var inspection = engine.inspect(source, isFile: isFile) else { return nil }
        // Adding again what was just removed: it isn't in the list, so it is no duplicate.
        if let id = inspection.existingID, leaving.contains(id) {
            finishRemoval()
            inspection.existingID = nil
        }
        return inspection
    }

    // MARK: - Commands on a group of torrents

    func start(_ ids: Set<Torrent.ID>) { ids.forEach(engine.resume) }
    func stop(_ ids: Set<Torrent.ID>) { ids.forEach(engine.pause) }
    /// What Settings says a double click does.
    func doubleClick(_ id: Torrent.ID) {
        guard let torrent = torrent(id) else { return }
        switch torrent.progress >= 1 ? TorrentSettings.dblCompleted : TorrentSettings.dblDownloading {
        case 1: showInFinder(id)
        case 2: break
        default: if torrent.state.isPaused { start([id]) } else { stop([id]) }
        }
    }
    func startAll() { torrents.filter(\.state.isPaused).forEach { engine.resume($0.id) } }
    func stopAll() { torrents.filter { !$0.state.isPaused }.forEach { engine.pause($0.id) } }

    func ask(_ prompt: TorrentPrompt) { self.prompt = prompt }

    /// What a dialog that asks for text starts with.
    func startText(_ prompt: TorrentPrompt) -> String {
        switch prompt {
        case .rename(let id): torrent(id)?.name ?? ""
        case .comment(let id): torrent(id)?.comment ?? ""
        case .editTracker(_, let url), .editWebSeed(_, let url): url
        case .location(let ids): ids.first.flatMap(torrent)?.finalPath ?? ""
        case .categoryPath(let name): categoryPath(name) ?? ""
        case .renameTag(let name): name
        default: ""
        }
    }

    /// Every Remove command ends up here, so "Confirm when removing" applies to all of them.
    func requestRemoval(_ ids: Set<Torrent.ID>) {
        guard !ids.isEmpty else { return }
        if TorrentSettings.confirmOnDelete { ask(.remove(ids)) } else { beginRemoval(ids, files: .keep, wasAsked: false) }
    }

    /// At once and for good, for requests that come from outside the app.
    func remove(_ ids: Set<Torrent.ID>, files: RemovedFiles) {
        ids.forEach { engine.remove($0, files: files) }
        selection.subtract(ids)
    }

    /// Takes them out of the list and stops them. The engine lets go of them, and of their files,
    /// when the time to undo is over.
    func beginRemoval(_ ids: Set<Torrent.ID>, files: RemovedFiles, wasAsked: Bool) {
        finishRemoval()
        let gone = torrents.filter { ids.contains($0.id) }
        guard !gone.isEmpty else { return }
        let running = gone.filter { !$0.state.isPaused }
        let removable = RemovalQuestion.removable(gone, isRemote: isRemote)
        running.forEach { engine.pause($0.id) }
        removal = Removal(torrents: Set(gone.map(\.id)), name: gone.count == 1 ? gone[0].name : nil,
                          running: Set(running.map(\.id)), forced: Set(running.filter(\.isForced).map(\.id)),
                          files: files, offer: wasAsked ? nil : removable, hasFiles: removable != nil)
        leaving.formUnion(ids)
        showTorrents()
        selection.subtract(ids)
        holdRemoval(false)
    }

    /// Waits as long as `hold` is true, then the full time again.
    func holdRemoval(_ hold: Bool) {
        guard removal != nil else { return }
        removalTimer?.cancel()
        removal?.end = hold ? nil : .now + Removal.time
        guard !hold else { return }
        removalTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Removal.time))
            if !Task.isCancelled { self?.finishRemoval() }
        }
    }

    func removeFilesToo() {
        guard let offer = removal?.offer else { return }
        removal?.files = offer
    }

    func undoRemoval() {
        guard let removal else { return }
        removalTimer?.cancel()
        self.removal = nil
        leaving.subtract(removal.torrents)
        for id in removal.running { if removal.forced.contains(id) { engine.forceStart(id) } else { engine.resume(id) } }
        showTorrents()
        selection = removal.torrents
    }

    func finishRemoval() {
        guard let removal else { return }
        removalTimer?.cancel()
        self.removal = nil
        removal.torrents.forEach { engine.remove($0, files: removal.files) }
    }

    func queueMove(_ ids: Set<Torrent.ID>, _ move: QueueMove) {
        // Moving a block keeps its own order only if it is walked from the right end.
        let ordered = torrents.filter { ids.contains($0.id) }.sorted { $0.queueSort < $1.queueSort }.map(\.id)
        let walk = move == .top || move == .down ? ordered.reversed() : ordered
        walk.forEach { engine.queueMove($0, move) }
    }

    func toggleTag(_ tag: String, on ids: Set<Torrent.ID>, enabled: Bool) {
        for torrent in torrents where ids.contains(torrent.id) {
            var tags = Set(torrent.tags)
            if enabled { tags.insert(tag) } else { tags.remove(tag) }
            engine.setTags(torrent.id, tags: tags.sorted())
        }
    }

    func removeAllTags(from ids: Set<Torrent.ID>) { ids.forEach { engine.setTags($0, tags: []) } }

    // MARK: - Groups in the sidebar

    func torrents(in selection: SidebarSelection) -> Set<Torrent.ID> { Set(torrents.filter { matches($0, selection) }.map(\.id)) }

    func createTag(_ name: String) { engine.createTag(name) }
    func deleteTag(_ name: String) {
        sidebar.clear(.tag(name))
        engine.deleteTag(name)
    }
    /// To a name that is there already: the two become one.
    func renameTag(_ name: String, to newName: String) {
        guard newName != name, !newName.isEmpty else { return }
        engine.createTag(newName)
        toggleTag(newName, on: torrents(in: .tag(name)), enabled: true)
        deleteTag(name)
    }
    var unusedTags: [String] { tagNames.filter { tag in !torrents.contains { $0.tags.contains(tag) } } }
    func deleteUnusedTags() { unusedTags.forEach(deleteTag) }
    var unusedCategories: [String] {
        categoryNames.filter { name in !torrents.contains { $0.category == name || $0.category.hasPrefix(name + "/") } }
    }
    func deleteUnusedCategories() { unusedCategories.forEach(deleteCategory) }

    /// Takes a tracker away from every torrent that has it.
    func removeTracker(host: String) {
        for torrent in torrents {
            let urls = torrent.trackers.map(\.url).filter { Self.trackerHost($0) == host }
            if !urls.isEmpty { engine.removeTrackers(torrent.id, urls: urls) }
        }
        sidebar.clear(.tracker(host))
    }

    // MARK: - Trackers, peers and files

    func replaceTracker(_ id: Torrent.ID, _ old: String, with new: String) {
        guard let torrent = torrent(id) else { return }
        engine.setTrackers(id, torrent.trackers.filter { !$0.isPeerSource }.map {
            TrackerEdit(url: $0.url == old ? new : $0.url, tier: Int($0.tier) ?? 0)
        })
    }

    /// One tracker per line, with an empty line between tiers.
    func trackersText(_ id: Torrent.ID) -> String {
        let trackers = (torrent(id)?.trackers ?? []).filter { !$0.isPeerSource }
        let tiers = Dictionary(grouping: trackers) { Int($0.tier) ?? 0 }
        return tiers.keys.sorted().map { tiers[$0]!.map(\.url).joined(separator: "\n") }.joined(separator: "\n\n")
    }

    static func tiers(in text: String) -> [[String]] {
        text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            .split(separator: "", omittingEmptySubsequences: true).map(Array.init)
    }

    func setTrackers(_ id: Torrent.ID, text: String) {
        engine.setTrackers(id, Self.tiers(in: text).enumerated().flatMap { tier, urls in urls.map { TrackerEdit(url: $0, tier: tier) } })
    }

    func addPeers(_ id: Torrent.ID, text: String) {
        let addresses = text.split(whereSeparator: \.isWhitespace).map(String.init)
        let count = engine.addPeers(id, addresses: addresses)
        if count < addresses.count {
            message = AppMessage(title: count == 0 ? "No peers were added" : "\(addresses.count - count) of the peers weren\u{2019}t added",
                                 text: "Write them as 192.0.2.1:6881 or [2001:db8::1]:6881.")
        }
    }

    func banPeers(_ peers: [Peer]) {
        if isRemote {
            engine.banPeers(peers.map { $0.ip.contains(":") ? "[\($0.ip)]:\($0.port)" : $0.address })
        } else {
            banPeers(Set(peers.map(\.ip)))
        }
    }

    func banPeers(_ addresses: Set<String>) {
        let all = Set(TorrentSettings.bannedPeers).union(addresses)
        UserDefaults.standard.set(all.sorted().joined(separator: "\n"), forKey: "bannedPeers")
        addresses.sorted().forEach { log("\($0) is banned.") }
        engine.reloadSettings()
    }

    // MARK: - What happens by itself

    func log(_ message: String, _ level: LogEntry.Level = .normal) { logStore.add(message, level) }

    /// The log and the notifications are all that a remote torrent's events are for: what
    /// Settings says to run is about the files on this Mac.
    private func handleRemote(_ events: [EngineEvent]) {
        for event in events {
            let name = "\u{201C}\(event.message)\u{201D} on \(remote?.server.displayName ?? "")"
            logStore.add(event.kind == .added ? "Added: \(name)" : "Finished: \(name)", event.level, date: event.date)
            if event.kind == .finished, let torrent = torrents.first(where: { $0.hash == event.hash }) ?? engine.torrents.first(where: { $0.hash == event.hash }) {
                system.torrentFinished(torrent, on: remote?.server.displayName)
            }
        }
    }

    private func handle(_ events: [EngineEvent]) {
        if isRemote { handleRemote(events); return }
        var notMoved: Set<String> = []
        for event in events {
            let name = "\u{201C}\(event.message)\u{201D}"
            let text: String
            switch event.kind {
            case .peerBlocked: logStore.addBlockedPeer(event.message, date: event.date); continue
            case .added: text = "Added: \(name)"; event.hash.map { _ = justAdded.insert($0) }
            case .addFailed: text = "A torrent couldn\u{2019}t be added. \(event.message)"
            case .metadata:
                text = "The file list has arrived: \(name)"
                if let torrent = torrents.first(where: { $0.hash == event.hash }) { Automation.metadataKnown(torrent, data: engine.torrentData(torrent.id)) }
            case .checked: text = "Checked: \(name)"
            case .finished: text = "Finished: \(name)"; event.hash.map { justFinished[$0] = 0 }
            case .moved:
                text = "Moved: \(event.message)"
            case .moveFailed:
                text = event.message
                event.hash.map { _ = notMoved.insert($0) }
            case .externalAddress: text = "External address: \(event.message)"; DynamicDNS.addressChanged(event.message)
            case .log: text = event.message
            case .error:
                text = event.message
                // One dialog, also when every torrent on the disk stops.
                if text.contains("No space left on device"), message == nil { diskIsFull(torrents.first { $0.hash == event.hash }) }
            case .filesLeft:
                text = event.message
                message = AppMessage(title: "The files aren\u{2019}t in the Trash", text: event.message)
            }
            logStore.add(text, event.level, date: event.date)
        }
        if !notMoved.isEmpty { couldNotMove(engine.torrents.filter { notMoved.contains($0.hash) }) }
    }

    /// A missing disk is told once, not for every download that belongs there or for every try.
    private func couldNotMove(_ all: [Torrent]) {
        let title = "The files couldn\u{2019}t be moved"
        // With a finish path but not marked: another folder was chosen, and it goes there now.
        let new = all.filter { $0.finishPath == nil || $0.couldNotMove && !unreachableFolders.contains($0.finalPath) }
        guard let torrent = new.first else { return }
        // It is tried again, so it can wait until the first dialog is closed. A move by hand isn't.
        guard !messages.contains(where: { $0.title == title }) || new.contains(where: { $0.finishPath == nil }) else { return }
        unreachableFolders.formUnion(new.filter(\.couldNotMove).map(\.finalPath))
        let folder = torrent.finalPath, parts = (folder as NSString).pathComponents
        let isDiskAway = parts.count > 2 && parts[1] == "Volumes" && !FileManager.default.fileExists(atPath: "/Volumes/" + parts[2])
        let reason = isDiskAway && torrent.finishPath != nil ? "The disk \u{201C}\(parts[2])\u{201D} isn\u{2019}t connected. " : ""
        message = AppMessage(title: title, item: new.count == 1 ? torrent.name : "\(new.count) torrents",
                             text: reason + "The files are still in \((torrent.savePath as NSString).abbreviatingWithTildeInPath). "
                                 + (torrent.finishPath != nil ? "SwiftTorrent tries again every few minutes." : "The log says why."))
    }

    private func diskIsFull(_ torrent: Torrent?) {
        let needed = torrent.map { "\(Format.size($0.remaining)) are still needed. " } ?? ""
        message = AppMessage(title: "The disk is full", item: torrent?.name ?? "",
                             text: needed + "The torrent has stopped. Make room, then start it again.",
                             action: torrent.map { torrent in .init(label: "Show in Finder") { [weak self] in self?.showInFinder(torrent.id) } })
    }

    /// Runs what waited for a torrent: a new one has to be in the list, and a finished one has
    /// to be in its final folder, under its final name.
    private func runPendingActions(isNewSecond: Bool) {
        guard !justAdded.isEmpty || !justFinished.isEmpty else { return }
        for torrent in torrents {
            if justAdded.remove(torrent.hash) != nil {
                Automation.torrentAdded(torrent)
                if torrent.hasMetadata { Automation.metadataKnown(torrent, data: engine.torrentData(torrent.id)) }
            }
            guard isNewSecond, let quiet = justFinished[torrent.hash] else { continue }
            // A disk that is away can't hold up the rest for good.
            guard torrent.finishPath == nil || torrent.couldNotMove, torrent.state != .moving, torrent.state != .checking else { justFinished[torrent.hash] = 0; continue }
            justFinished[torrent.hash] = quiet + 1
            guard quiet >= 2 else { continue }
            justFinished[torrent.hash] = nil
            system.torrentFinished(torrent)
            Automation.torrentFinished(torrent, data: engine.torrentData(torrent.id))
            if whenDone != .nothing, justFinished.isEmpty, !torrents.contains(where: { $0.progress < 1 && !$0.state.isPaused && $0.state != .error }) {
                startCountdown()
            }
        }
        let known = Set(torrents.map(\.hash))
        justFinished = justFinished.filter { known.contains($0.key) }
    }

    private func startCountdown() {
        guard whenDoneCountdown == nil else { return }
        whenDoneCountdown = Self.whenDoneSeconds
        Task {
            while let left = whenDoneCountdown, left > 0 {
                try? await Task.sleep(for: .seconds(1))
                if whenDoneCountdown != nil { whenDoneCountdown = left - 1 }
            }
            guard whenDoneCountdown != nil else { return }
            finishWhenDone()
        }
    }

    static let whenDoneSeconds = 20

    func finishWhenDone() {
        guard whenDoneCountdown != nil else { return }
        whenDoneCountdown = nil
        whenDone.perform()
    }

    func cancelWhenDone() { whenDoneCountdown = nil; whenDone = .nothing }

    /// The trackers to add to new downloads can come from a list on the web.
    func fetchExtraTrackers() {
        guard TorrentSettings.flag("extraTrackersURLEnabled", false), let url = URL(string: TorrentSettings.text("extraTrackersURL")),
              Self.isWebAddress(url.absoluteString) else { return }
        Task {
            guard let (data, _) = try? await ProxyConfiguration.session(for: \.forGeneral).data(from: url) else {
                log("The list of extra trackers couldn\u{2019}t be downloaded.", .warning)
                return
            }
            let lines = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { line in ["udp://", "http://", "https://", "wss://"].contains { line.hasPrefix($0) } }
            UserDefaults.standard.set(lines.joined(separator: "\n"), forKey: "extraTrackersFetched")
            log("\(lines.count) extra trackers are ready for new downloads.", .info)
        }
    }

    // MARK: - Lock

    static var isLockSet: Bool { !TorrentSettings.text("lockPassword").isEmpty }
    func lock() { isLocked = Self.isLockSet }
    func unlock(_ password: String) -> Bool {
        guard PasswordHash.matches(password, TorrentSettings.text("lockPassword")) else { return false }
        isLocked = false
        return true
    }

    func addTrackers(_ id: Torrent.ID, urls: [String]) { engine.mergeTrackers(id, trackers: urls) }
    func removeTrackers(_ id: Torrent.ID, urls: [String]) { engine.removeTrackers(id, urls: urls) }

    // MARK: - Finder and clipboard

    /// Shows the torrent's own file or folder selected in Finder, or the folder it will be in
    /// when nothing is on disk yet.
    func showInFinder(_ id: Torrent.ID) {
        guard !isRemote, let torrent = torrent(id), !torrent.savePath.isEmpty else { return }
        Self.showInFinder(content: torrent.contentPath, folder: torrent.savePath)
    }

    static func showInFinder(content: String, folder: String) {
        if FileManager.default.fileExists(atPath: content) {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: content)])
        } else {
            NSWorkspace.shared.open(URL(fileURLWithPath: folder))
        }
    }

    /// Copies one thing about each torrent, a line for each.
    func copy(_ ids: Set<Torrent.ID>, _ value: (Torrent) -> String) {
        Self.copy(torrents.filter { ids.contains($0.id) }.map(value).filter { !$0.isEmpty }.joined(separator: "\n"))
    }

    func copyMagnetLinks(_ ids: Set<Torrent.ID>) {
        let links = torrents.filter { ids.contains($0.id) }.compactMap { engine.magnetLink(for: $0.id) }
        Self.copy(links.joined(separator: "\n"))
    }

    static func copy(_ string: String) {
        guard !string.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }

    func chooseLocation(_ ids: Set<Torrent.ID>, primary: Torrent.ID) {
        if isRemote { ask(.location(ids)); return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Move Here"
        if let torrent = torrent(primary) { panel.directoryURL = URL(fileURLWithPath: torrent.savePath) }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        ids.forEach { engine.setLocation($0, path: url.path) }
    }

    /// One torrent asks for a file name, several for a folder.
    private static let noTorrentFile = "A magnet link has none until its file list has arrived, and a v2 torrent sometimes not until it is complete."

    func chooseExport(_ ids: Set<Torrent.ID>) {
        guard ids.count > 1 else { ids.first.map(chooseExport); return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Export Here"
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let chosen = torrents.filter { ids.contains($0.id) }
        var left = chosen.count, failed = 0
        for torrent in chosen {
            let name = torrent.name.replacingOccurrences(of: "/", with: "_") + ".torrent"
            engine.exportTorrent(torrent.id, to: folder.appendingPathComponent(name).path) { [weak self] worked in
                left -= 1
                if !worked { failed += 1 }
                guard left == 0, failed > 0 else { return }
                self?.message = AppMessage(title: "\(counted(failed, "torrent file")) couldn\u{2019}t be saved", text: Self.noTorrentFile)
            }
        }
    }

    func chooseExport(_ id: Torrent.ID) {
        guard let torrent = torrent(id) else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = torrent.name + ".torrent"
        panel.allowedContentTypes = [.torrent]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        engine.exportTorrent(id, to: url.path) { [weak self] worked in
            if !worked { self?.message = AppMessage(title: "The torrent file couldn\u{2019}t be saved", item: torrent.name, text: Self.noTorrentFile) }
        }
    }

    // Per-torrent actions (used by the context menu).
    func forceStart(_ id: Torrent.ID) { engine.forceStart(id) }
    func forceRecheck(_ id: Torrent.ID) { engine.forceRecheck(id) }
    func forceReannounce(_ id: Torrent.ID) { engine.forceReannounce(id) }
    func renameTorrent(_ id: Torrent.ID, name: String) { engine.renameTorrent(id, name: name) }
    func setSequential(_ id: Torrent.ID, enabled: Bool) { engine.setSequential(id, enabled: enabled) }
    func setDownloadLimit(_ id: Torrent.ID, kiB: Int) { engine.setDownloadLimit(id, bytesPerSecond: kiB * 1024) }
    func setUploadLimit(_ id: Torrent.ID, kiB: Int) { engine.setUploadLimit(id, bytesPerSecond: kiB * 1024) }
    func setRatioLimit(_ id: Torrent.ID, ratio: Double?) { engine.setRatioLimit(id, ratio: ratio) }
    func setSeedTimeLimit(_ id: Torrent.ID, minutes: Int?) { engine.setSeedTimeLimit(id, minutes: minutes) }
    func setFirstLastPiece(_ id: Torrent.ID, enabled: Bool) { engine.setFirstLastPiece(id, enabled: enabled) }
    func setCategoryPath(_ name: String, path: String) { engine.setCategoryPath(name, path: path) }
    func categoryPath(_ name: String) -> String? { engine.categoryPath(name) }
    func createCategory(_ name: String, folder: String = "") {
        engine.createCategory(name)
        if !folder.isEmpty { engine.setCategoryPath(name, path: folder) }
    }
    func deleteCategory(_ name: String) {
        // The deleted row vanishes from the sidebar; if it was the active filter, fall back
        // to All so the list doesn't filter to an empty, unrecoverable state.
        sidebar.clear(.category(name))
        engine.deleteCategory(name)
        // Or the next new torrent would bring it back.
        if !isRemote, TorrentSettings.defaultCategory == name { UserDefaults.standard.removeObject(forKey: "defaultCategory") }
        CategoryIcons.shared.forget(name)
    }
    func setCategory(_ id: Torrent.ID, _ category: String) { engine.setCategory(id, category: category) }
    func reloadSettings() {
        engine.reloadSettings()
        guard !isRemote, !AppFolders.usesSampleData else { return }
        web.reload()
        EmbeddedTracker.reload()
        CountryLookup.shared.prepare()
    }

    func torrent(_ id: Torrent.ID) -> Torrent? { torrents.first { $0.id == id } }
}

struct SpeedSample: Identifiable {
    let id = UUID()
    let secondsAgo: Int
    let download: Int64
    let upload: Int64
}
