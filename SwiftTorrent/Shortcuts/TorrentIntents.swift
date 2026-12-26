import AppIntents
import Foundation

/// What can go wrong, in words that Shortcuts shows.
enum ShortcutError: Error, CustomLocalizedStringResourceConvertible {
    case notReady, locked, noLink, notATorrent, alreadyInList(String), timeIsOver, gone

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notReady: "SwiftTorrent is still starting. Try again in a moment."
        case .locked: "SwiftTorrent is locked. Unlock it first."
        case .noLink: "There is no magnet link or web address of a torrent file in this text."
        case .notATorrent: "This isn’t a torrent file, or it is damaged."
        case .alreadyInList(let name): "“\(name)” is already in the list."
        case .timeIsOver: "This time is already over."
        case .gone: "This torrent isn’t in the list any more."
        }
    }
}

/// The actions are about the torrents of this Mac, also when the window shows another server.
extension AppModel {
    /// A shortcut can start the app, and the torrents are there a moment later.
    static func forShortcuts(showsNames: Bool = false) async throws -> AppModel {
        let model = AppModel.shared
        for _ in 0..<100 where !model.isLoaded { try await Task.sleep(for: .milliseconds(100)) }
        guard model.isLoaded else { throw ShortcutError.notReady }
        if showsNames, model.isLocked { throw ShortcutError.locked }
        return model
    }

    func ids(of entities: [TorrentEntity]) -> Set<Torrent.ID> {
        let hashes = Set(entities.map(\.id))
        return Set(torrents.filter { hashes.contains($0.spotlightID) }.map(\.id))
    }
}

struct AddTorrentLinkIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Torrent Link"
    static let description = IntentDescription("Adds magnet links, or web addresses of torrent files. Put each on its own line.")

    @Parameter(title: "Links", inputOptions: String.IntentInputOptions(multiline: true)) var links: String
    @Parameter(title: "Category", optionsProvider: CategoryOptions()) var category: String?
    @Parameter(title: "Start Right Away", default: true) var starts: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Add torrents from \(\.$links)") { \.$category; \.$starts }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = try await AppModel.forShortcuts()
        let urls = AppModel.links(in: links)
        guard !urls.isEmpty else { throw ShortcutError.noLink }
        // The known ones first, so that nothing is added when one of them is wrong.
        for url in urls where url.scheme?.lowercased() == "magnet" { try model.checkForShortcuts(url.absoluteString, isFile: false) }
        for url in urls { model.add(url.absoluteString, options: .forShortcuts(category: category, starts: starts)) }
        return .result(dialog: urls.count == 1 ? "Added the torrent." : "Added \(urls.count) torrents.")
    }
}

struct AddTorrentFileIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Torrent File"
    static let description = IntentDescription("Adds torrent files.")

    @Parameter(title: "Files", supportedTypeIdentifiers: ["org.bittorrent.torrent"]) var files: [IntentFile]
    @Parameter(title: "Category", optionsProvider: CategoryOptions()) var category: String?
    @Parameter(title: "Start Right Away", default: true) var starts: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Add torrent files \(\.$files)") { \.$category; \.$starts }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = try await AppModel.forShortcuts()
        // Copies: Shortcuts may take its own files away before the engine has read them.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let paths = try files.enumerated().map { index, file in
            let copy = folder.appendingPathComponent("\(index).torrent")
            try file.data.write(to: copy)
            return copy.path
        }
        for path in paths { try model.checkForShortcuts(path, isFile: true) }
        for path in paths { model.add(path, isFile: true, options: .forShortcuts(category: category, starts: starts)) }
        return .result(dialog: paths.count == 1 ? "Added the torrent." : "Added \(paths.count) torrents.")
    }
}

struct StartTorrentsIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Torrents"
    static let description = IntentDescription("Starts the torrents you choose, or the ones from Find Torrents.")
    @Parameter(title: "Torrents") var torrents: [TorrentEntity]
    static var parameterSummary: some ParameterSummary { Summary("Start \(\.$torrents)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        let model = try await AppModel.forShortcuts()
        model.start(model.ids(of: torrents))
        return .result()
    }
}

struct StopTorrentsIntent: AppIntent {
    static let title: LocalizedStringResource = "Stop Torrents"
    static let description = IntentDescription("Stops the torrents you choose, or the ones from Find Torrents.")
    @Parameter(title: "Torrents") var torrents: [TorrentEntity]
    static var parameterSummary: some ParameterSummary { Summary("Stop \(\.$torrents)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        let model = try await AppModel.forShortcuts()
        model.stop(model.ids(of: torrents))
        return .result()
    }
}

/// Also what happens when a torrent is chosen in Spotlight.
struct OpenTorrentIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Torrent"
    static let description = IntentDescription("Opens SwiftTorrent with a torrent selected.")
    @Parameter(title: "Torrent") var target: TorrentEntity
    static var parameterSummary: some ParameterSummary { Summary("Open \(\.$target)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await AppModel.showFromSpotlight(target.id)
        return .result()
    }
}

struct ShowTorrentInFinderIntent: AppIntent {
    static let title: LocalizedStringResource = "Show Torrent in Finder"
    static let description = IntentDescription("Shows the files of a torrent in Finder.")
    @Parameter(title: "Torrent") var torrent: TorrentEntity
    static var parameterSummary: some ParameterSummary { Summary("Show \(\.$torrent) in Finder") }

    @MainActor
    func perform() async throws -> some IntentResult {
        let model = try await AppModel.forShortcuts(showsNames: true)
        guard let id = model.ids(of: [torrent]).first else { throw ShortcutError.gone }
        model.showInFinder(id)
        return .result()
    }
}

/// For "Search in App", when Spotlight finds more than it can show.
@available(macOS 14.2, *)
struct SearchTorrentsIntent: ShowInAppSearchResultsIntent {
    static let title: LocalizedStringResource = "Search Torrents"
    static let description = IntentDescription("Opens SwiftTorrent and finds torrents in the list.")
    static let searchScopes: [StringSearchScope] = [.general]
    @Parameter(title: "Text") var criteria: StringSearchCriteria
    static var parameterSummary: some ParameterSummary { Summary("Find \(\.$criteria) in the list") }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await AppModel.searchFromSpotlight(criteria.term)
        return .result()
    }
}

struct StartAllTorrentsIntent: AppIntent {
    static let title: LocalizedStringResource = "Start All Torrents"
    static let description = IntentDescription("Starts every torrent on this Mac.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await AppModel.forShortcuts().startAll()
        return .result(dialog: "All torrents are started.")
    }
}

struct StopAllTorrentsIntent: AppIntent {
    static let title: LocalizedStringResource = "Stop All Torrents"
    static let description = IntentDescription("Stops every torrent on this Mac.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await AppModel.forShortcuts().stopAll()
        return .result(dialog: "All torrents are stopped.")
    }
}

struct SlowDownIntent: AppIntent {
    static let title: LocalizedStringResource = "Slow Down"
    static let description = IntentDescription("Turns on the alternative speed limits, until a time you choose or until you turn them off.")
    @Parameter(title: "Until", description: "Empty = until you turn them off", kind: .dateTime) var until: Date?
    static var parameterSummary: some ParameterSummary { Summary("Slow down until \(\.$until)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = try await AppModel.forShortcuts()
        guard let until else {
            model.slowDown(until: nil)
            return .result(dialog: "The alternative speed limits are on.")
        }
        guard until > .now else { throw ShortcutError.timeIsOver }
        model.slowDown(until: until)
        return .result(dialog: "The alternative speed limits are on until \(until.formatted(date: .omitted, time: .shortened)).")
    }
}

struct FullSpeedIntent: AppIntent {
    static let title: LocalizedStringResource = "Full Speed"
    static let description = IntentDescription("Turns off the alternative speed limits.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await AppModel.forShortcuts().alternativeSpeedLimits = false
        return .result(dialog: "The alternative speed limits are off.")
    }
}

/// These are in Shortcuts, Spotlight and Siri without setting anything up.
struct TorrentShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StopAllTorrentsIntent(), phrases: ["Stop all torrents in \(.applicationName)", "Stop \(.applicationName)"],
                    shortTitle: "Stop All Torrents", systemImageName: "stop.circle")
        AppShortcut(intent: StartAllTorrentsIntent(), phrases: ["Start all torrents in \(.applicationName)"],
                    shortTitle: "Start All Torrents", systemImageName: "play.circle")
        AppShortcut(intent: SlowDownIntent(), phrases: ["Slow down \(.applicationName)"],
                    shortTitle: "Slow Down", systemImageName: "tortoise")
        AppShortcut(intent: FullSpeedIntent(), phrases: ["Full speed in \(.applicationName)"],
                    shortTitle: "Full Speed", systemImageName: "hare")
        AppShortcut(intent: AddTorrentLinkIntent(), phrases: ["Add a torrent to \(.applicationName)"],
                    shortTitle: "Add Torrent Link", systemImageName: "link")
        AppShortcut(intent: OpenTorrentIntent(), phrases: ["Open a torrent in \(.applicationName)"],
                    shortTitle: "Open Torrent", systemImageName: "arrow.up.forward.app")
        AppShortcut(intent: ShowTorrentInFinderIntent(), phrases: ["Show a torrent of \(.applicationName) in Finder"],
                    shortTitle: "Show in Finder", systemImageName: "folder")
    }
}

private extension AddOptions {
    static func forShortcuts(category: String?, starts: Bool) -> AddOptions {
        var options = AddOptions.defaults
        if let category, !category.isEmpty { options.category = category }
        options.startStopped = !starts
        return options
    }
}
