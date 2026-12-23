import AppKit
import Observation
import UserNotifications

/// The first launch: a small window that asks a few questions, one on each page. The main window waits
/// until it is done. The answers are normal settings and count at once, so closing it early is fine.
@MainActor
@Observable
final class Setup {
    enum Page: CaseIterable { case hello, folder, links, move, notifications, share, look, menuBar, ready }

    static let shared = Setup()
    private static let doneKey = "setupDone"

    /// The first launch, until the questions are over.
    private(set) var isNeeded = false
    /// From the Help menu, with the main window there or not.
    private(set) var isShownAgain = false
    private(set) var page = Page.hello
    private(set) var goesForward = true
    /// Torrents in the original qBittorrent that aren't here yet.
    private(set) var found = 0
    private(set) var imported: Int?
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
            let wasUsed = FileManager.default.fileExists(atPath: URL.applicationSupportDirectory.appending(path: "qBittorrentSwift").path)
            if wasUsed {
                // Downloads went to this folder before there was a setup. For these people they still do.
                if (defaults.string(forKey: "downloadPath") ?? "").isEmpty {
                    defaults.set(URL.homeDirectory.appending(path: "Downloads/qBittorrentSwift").path, forKey: "downloadPath")
                }
            } else {
                defaults.set(true, forKey: "maxRatioEnabled")
                defaults.set(2.0, forKey: "maxRatio")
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

    var pages: [Page] { Page.allCases.filter { $0 != .move || found > 0 || imported != nil || page == .move } }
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
        imported = nil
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
        guard QBittorrentLibrary.exists else { return }
        let entries = await Task.detached { QBittorrentLibrary(folder: QBittorrentLibrary.defaultFolder).entries }.value
        found = entries.filter { !model.isInList($0) }.count
    }

    func didImport(_ count: Int) { imported = count }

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
