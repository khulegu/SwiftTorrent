import AppIntents
import Foundation

/// A torrent in the Shortcuts app. Shortcuts makes the Find Torrents action from this by itself.
///
/// Saved shortcuts keep these names, so they can't be renamed any more.
struct TorrentEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Torrent", numericFormat: "\(placeholder: .int) torrents")
    static let defaultQuery = TorrentQuery()

    /// The info hash: the same one on every launch.
    let id: String
    @Property(title: "Name") var name: String
    @Property(title: "Status") var status: TorrentStatus
    @Property(title: "Progress (%)") var progress: Double
    @Property(title: "Size (Bytes)") var size: Int
    @Property(title: "Ratio") var ratio: Double
    @Property(title: "Category") var category: String
    @Property(title: "Tags") var tags: [String]
    @Property(title: "Date Added") var dateAdded: Date
    @Property(title: "Download Speed (Bytes per Second)") var downloadSpeed: Int
    @Property(title: "Upload Speed (Bytes per Second)") var uploadSpeed: Int
    @Property(title: "File Path") var path: String

    init(_ torrent: Torrent) {
        // Sample data has no hashes.
        id = torrent.hash.isEmpty ? torrent.name : torrent.hash
        name = torrent.name
        status = TorrentStatus(torrent.state)
        progress = (torrent.progress * 1000).rounded() / 10
        size = Int(torrent.selectedSize)
        ratio = torrent.ratio
        category = torrent.category
        tags = torrent.tags
        dateAdded = torrent.addedOn
        downloadSpeed = Int(torrent.downloadSpeed)
        uploadSpeed = Int(torrent.uploadSpeed)
        path = torrent.contentPath
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: TorrentStatus.caseDisplayRepresentations[status]?.title)
    }
}

/// What a torrent is doing, in fewer words than the list has.
enum TorrentStatus: String, AppEnum {
    case downloading, seeding, stopped, completed, checking, moving, error

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Status"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .downloading: "Downloading", .seeding: "Seeding", .stopped: "Stopped", .completed: "Completed",
        .checking: "Checking", .moving: "Moving", .error: "Errored"
    ]

    init(_ state: TorrentState) {
        self = switch state {
        case .downloadingMetadata, .downloading, .stalledDownloading, .queuedDownload: .downloading
        case .uploading, .stalledUploading, .queuedUpload: .seeding
        case .pausedDownload: .stopped
        case .pausedUpload, .completed: .completed
        case .checking: .checking
        case .moving: .moving
        case .error: .error
        }
    }
}

struct TorrentQuery: EnumerableEntityQuery, EntityStringQuery {
    @MainActor
    func allEntities() async throws -> [TorrentEntity] { try await AppModel.forShortcuts(showsNames: true).torrents.map(TorrentEntity.init) }

    func entities(for identifiers: [String]) async throws -> [TorrentEntity] {
        let wanted = Set(identifiers)
        return try await allEntities().filter { wanted.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [TorrentEntity] {
        try await allEntities().filter { $0.name.localizedCaseInsensitiveContains(string) }
    }

    /// The newest ones, for the menu where a torrent is chosen.
    func suggestedEntities() async throws -> [TorrentEntity] {
        Array(try await allEntities().sorted { $0.dateAdded > $1.dateAdded }.prefix(50))
    }
}

struct CategoryOptions: DynamicOptionsProvider {
    @MainActor
    func results() async throws -> [String] { try await AppModel.forShortcuts(showsNames: true).categoryNames }
}
