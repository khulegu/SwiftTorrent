import AppKit
import Observation
import UserNotifications

/// The first launch: a small window that asks a few questions, one on each page. The main window waits
/// until it is done. The answers are normal settings and count at once, so closing it early is fine.
@MainActor
@Observable
final class Setup {
    /// qBittorrent comes right after the hello, so the other pages already have its answers.
    enum Page: CaseIterable { case hello, move, folder, links, notifications, share, look, table, menuBar, ready }

    static let shared = Setup()
    private static let doneKey = "setupDone"

    /// The first launch, until the questions are over.
    private(set) var isNeeded = false
    /// From the Help menu, with the main window there or not.
    private(set) var isShownAgain = false
    private(set) var page = Page.hello
    private(set) var goesForward = true
    /// What the original qBittorrent has and this app doesn't, nil without any.
    private(set) var library: QBittorrentLibrary?
    /// False until it is known whether there is a page about qBittorrent.
    private(set) var hasLooked = false
    var chosenParts: Set<QBittorrentLibrary.Part> = []
    var isQBittorrentRunning = false
    /// "24 torrents", "3 categories" and so on, once they are here.
    private(set) var brought: [String]?
    private(set) var notifications: UNAuthorizationStatus?
    /// Quitting closes the window too, but it is no answer: the questions come back.
    @ObservationIgnored var isQuitting = false
    /// Opened before there was a main window to show them in.
    @ObservationIgnored private var waiting: [URL] = []

    /// Made before the engine, because that reads the settings and makes the data folder.
    private init() {
        guard !Self.isPreview else { return }
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Self.doneKey) == nil {
            let wasUsed = AppFolders.hasData
            if wasUsed {
                // Downloads went to this folder before there was a setup. For these people they still do.
                if (defaults.string(forKey: "downloadPath") ?? "").isEmpty {
                    defaults.set(URL.homeDirectory.appending(path: "Downloads/qBittorrentSwift").path, forKey: "downloadPath")
                }
            } else {
                defaults.set(true, forKey: "maxRatioEnabled")
                defaults.set(2.0, forKey: "maxRatio")
                // Who had the app before there were two looks keeps the one they know.
                defaults.set(TableLook.minimal.rawValue, forKey: TableLook.key)
            }
            defaults.set(wasUsed, forKey: Self.doneKey)
        }
        isNeeded = !defaults.bool(forKey: Self.doneKey)
        // To look at one page: QBT_SETUP_PAGE=3
        if let number = ProcessInfo.processInfo.environment["QBT_SETUP_PAGE"].flatMap(Int.init), Page.allCases.indices.contains(number) {
            page = Page.allCases[number]
        }
    }

    private static let isPreview = ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"

    // MARK: - Pages

    var pages: [Page] { Page.allCases.filter { $0 != .move || library != nil || brought != nil || page == .move } }
    var number: Int { pages.firstIndex(of: page) ?? 0 }

    /// The item in the menu bar appears together with the question about it.
    var showsMenuBarItem: Bool { !isNeeded || number >= (pages.firstIndex(of: .menuBar) ?? 0) }

    func go(_ step: Int) {
        guard pages.indices.contains(number + step) else { return }
        goesForward = step > 0
        page = pages[number + step]
    }

    func startAgain() {
        isShownAgain = true
        page = .hello
        goesForward = true
        brought = nil
        library = nil
        hasLooked = false
    }

    /// Before anything that opens the main window: until then `AfterSetup` sends it away.
    func finish() {
        guard isNeeded else { return }
        isNeeded = false
        UserDefaults.standard.set(true, forKey: Self.doneKey)
    }

    func open(_ url: URL) { waiting.append(url) }
    func takeWaiting() -> [URL] { defer { waiting = [] }; return waiting }

    // MARK: - What is already there

    func look(in model: AppModel) async {
        await readNotifications()
        await readQBittorrent(for: model)
        hasLooked = true
    }

    func readQBittorrent(for model: AppModel) async {
        guard QBittorrentLibrary.exists, brought == nil else { return }
        let all = await Task.detached { QBittorrentLibrary(folder: QBittorrentLibrary.defaultFolder) }.value
        let missing = model.missing(from: all), parts = Set(missing.parts), isFirst = library == nil
        library = parts.isEmpty ? nil : missing
        // Who only looks at the questions again has settings of their own by now.
        if isFirst { chosenParts = isNeeded ? parts : parts.subtracting([.settings]) } else { chosenParts.formIntersection(parts) }
    }

    func bring(to model: AppModel) {
        guard let library else { return }
        model.importLibrary(library, parts: chosenParts, startRunning: true)
        didBring(library.summary(chosenParts), chosenParts)
    }

    func didBring(_ items: [String], _ parts: Set<QBittorrentLibrary.Part>) {
        chosenParts = parts
        brought = items
    }

    /// What is left to do by hand after it.
    var noteAfterMove: String? {
        guard let library else { return nil }
        if chosenParts.contains(.settings), library.settings.contains(where: { $0.values["proxyLogin"] as? Bool == true }) { return "Type the password of your proxy again in Settings > Connection. It doesn\u{2019}t come along." }
        if chosenParts.contains(.plugins), SearchStore.python == nil { return "The search plugins need Python 3. They wait until you install it." }
        if chosenParts.contains(.torrents) { return "Don\u{2019}t run the same torrents in qBittorrent too: both use the same files." }
        return nil
    }

    func readNotifications() async {
        guard !Self.isPreview else { return }
        notifications = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    func turnOnNotifications() async {
        UserDefaults.standard.set(true, forKey: "notifyOnCompletion")
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        await readNotifications()
    }
}
