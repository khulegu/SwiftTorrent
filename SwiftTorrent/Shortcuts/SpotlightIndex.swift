import AppIntents
import AppKit
import CoreSpotlight

/// Puts the torrents of this Mac in Spotlight, and takes them out when they are gone. With a
/// password on the app there are none, because anybody at this Mac could read their names there.
@MainActor
final class SpotlightIndex {
    static let shared = SpotlightIndex()
    static let key = "showInSpotlight"

    /// What Spotlight shows. A change of anything else, like the speed, isn't worth the work.
    private struct Entry: Equatable {
        var name: String, status: TorrentStatus, size: Int64, category: String, tags: [String]
    }

    private static let domain = "torrents", batch = 200
    private let index = CSSearchableIndex(name: "Torrents")
    /// nil until the first time, when what an earlier launch left goes away.
    private var shown: [String: Entry]?
    private var work: Task<Void, Never>?
    private var isBroken = false
    private lazy var picture = NSImage(named: "TorrentFile").flatMap(Self.png)

    private static var isWanted: Bool { TorrentSettings.flag(key, true) && !AppModel.isLockSet }

    /// Sample data stays out, unless a test asks for it.
    private static var isPossible: Bool {
        CSSearchableIndex.isIndexingAvailable() && (!AppFolders.usesSampleData || ProcessInfo.processInfo.environment["QBT_SPOTLIGHT"] == "1")
    }

    func update(_ torrents: [Torrent]) {
        guard Self.isPossible, !isBroken, work == nil else { return }
        let found = Self.isWanted ? torrents : []
        let wanted = Dictionary(found.map { torrent in
            (torrent.spotlightID, Entry(name: torrent.name, status: TorrentStatus(torrent.state), size: torrent.selectedSize, category: torrent.category, tags: torrent.tags))
        }, uniquingKeysWith: { first, _ in first })
        guard wanted != shown else { return }

        let old = shown
        let changed = found.filter { old?[$0.spotlightID] != wanted[$0.spotlightID] }.map(item)
        let gone = old?.keys.filter { wanted[$0] == nil } ?? []
        work = Task {
            defer { work = nil }
            do {
                if old == nil {
                    try await index.deleteSearchableItems(withDomainIdentifiers: [Self.domain])
                } else if !gone.isEmpty {
                    try await index.deleteSearchableItems(withIdentifiers: gone)
                }
                for start in stride(from: 0, to: changed.count, by: Self.batch) {
                    try await index.indexSearchableItems(Array(changed[start..<min(start + Self.batch, changed.count)]))
                }
                shown = wanted
            } catch {
                isBroken = true   // until the next launch, instead of trying every few seconds
                AppModel.shared.log("The torrents couldn\u{2019}t be added to Spotlight. \(error.localizedDescription)", .warning)
            }
        }
    }

    private func item(_ torrent: Torrent) -> CSSearchableItem {
        let entity = TorrentEntity(torrent)
        let facts = CSSearchableItemAttributeSet(contentType: .item)
        facts.displayName = torrent.name
        facts.title = torrent.name
        // "Some.Film.2010" is also found by "some film".
        facts.alternateNames = [torrent.name.replacing(/[._]+/, with: " ")]
        facts.contentDescription = [String(localized: entity.statusTitle), Format.size(torrent.selectedSize), torrent.category]
            .filter { !$0.isEmpty }.joined(separator: ", ")
        facts.keywords = ["torrent", torrent.category].filter { !$0.isEmpty } + torrent.tags
        facts.addedDate = torrent.addedOn
        facts.thumbnailData = picture
        let item = CSSearchableItem(uniqueIdentifier: torrent.spotlightID, domainIdentifier: Self.domain, attributeSet: facts)
        item.expirationDate = .distantFuture   // otherwise it is gone after a month
        if #available(macOS 15, *) { item.associateAppEntity(entity) }
        return item
    }

    private static func png(_ image: NSImage) -> Data? {
        let side = 128
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        return bitmap.representation(using: .png, properties: [:])
    }
}

extension Torrent {
    /// The info hash: the same one on every launch. Sample data has none.
    var spotlightID: String { hash.isEmpty ? name : hash }
}

@available(macOS 15, *)
extension TorrentEntity: IndexedEntity {}

/// Opens the main window from places that have no view, like Spotlight. The menu bar fills it in.
@MainActor
enum MainWindow {
    static var open: () -> Void = {}
}

extension AppModel {
    /// The main window on this Mac's own torrents, with one of them selected.
    static func showFromSpotlight(_ id: String) async throws {
        let model = try await showForSpotlight()
        model.reveal(Set(model.torrents.filter { $0.spotlightID == id }.map(\.id)))
    }

    static func searchFromSpotlight(_ text: String) async throws {
        let model = try await showForSpotlight()
        model.sidebar.showAll()
        model.searchText = text
    }

    private static func showForSpotlight() async throws -> AppModel {
        let model = try await forShortcuts()
        if Servers.shared.current !== model { Servers.shared.show(nil) }
        MainWindow.open()
        NSApp.activate()
        try await Task.sleep(for: .milliseconds(200))   // a new window has no list to scroll yet
        return model
    }
}
