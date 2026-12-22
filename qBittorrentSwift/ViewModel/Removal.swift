import Foundation

/// What the Remove dialog asks about.
struct RemovalQuestion {
    struct Item: Identifiable {
        let id: Torrent.ID
        let name: String
        let size: Int64   // on disk
    }
    let items: [Item]
    /// How the files can go; nil when nothing is downloaded yet.
    let files: RemovedFiles?
    let label: String
    let detail: String

    var isMany: Bool { items.count > 1 }

    @MainActor
    init(_ torrents: [Torrent], server: String?) {
        items = torrents.map { Item(id: $0.id, name: $0.name, size: $0.completedBytes) }
        files = Self.removable(torrents, isRemote: server != nil)
        let bytes = items.reduce(0) { $0 + $1.size }
        let size = bytes > 0 ? Format.size(bytes) : nil
        if let server {
            label = "Also delete the files from \u{201C}\(server)\u{201D}"
            detail = [size, "This can\u{2019}t be undone."].compactMap { $0 }.joined(separator: ". ")
        } else {
            let folders = Set(torrents.map(\.savePath))
            let place = folders.count == 1 ? "in \((folders.first! as NSString).lastPathComponent)" : "in \(folders.count) folders"
            let text = [size, place].compactMap { $0 }.joined(separator: " ")
            label = files == .erase ? "Also delete the files" : "Also move the files to the Trash"
            detail = files == .erase ? "\(text). This disk has no Trash, so it can\u{2019}t be undone." : text
        }
    }

    /// The Trash where there is one. A server's files, and those on most network disks, can only be deleted.
    static func removable(_ torrents: [Torrent], isRemote: Bool) -> RemovedFiles? {
        if isRemote { return torrents.contains { $0.completedBytes > 0 } ? .erase : nil }
        let files = FileManager.default
        guard torrents.contains(where: { $0.completedBytes > 0 || !$0.contentName.isEmpty && files.fileExists(atPath: $0.contentPath) }) else { return nil }
        return Set(torrents.map(\.savePath)).allSatisfy(hasTrash) ? .trash : .erase
    }

    private static func hasTrash(_ folder: String) -> Bool {
        let folder = URL(fileURLWithPath: folder)
        guard FileManager.default.fileExists(atPath: folder.path) else { return true }   // nothing there to delete
        // Another disk gets its Trash the first time it is needed, so it may have to be made to know.
        return [false, true].contains {
            (try? FileManager.default.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: folder, create: $0)) != nil
        }
    }
}

/// Torrents that have left the list, but not the engine: they are stopped, and for a short time
/// they can come back as they were.
struct Removal: Identifiable {
    static let time: TimeInterval = 10

    let id = UUID()
    let torrents: Set<Torrent.ID>
    let name: String?            // nil for more than one
    let running: Set<Torrent.ID>
    let forced: Set<Torrent.ID>
    var files: RemovedFiles
    /// How the files can still go too: when there was no dialog to ask. nil = no such button.
    var offer: RemovedFiles?
    /// When it becomes final; nil while the pointer is on the message.
    var end: Date?

    var title: String { name == nil ? "\(torrents.count) torrents" : "\u{201C}\(name!)\u{201D}" }
    var note: String {
        switch files {
        case .keep: hasFiles ? " Files kept." : ""
        case .trash: " Files go to the Trash."
        case .erase: " Files will be deleted."
        }
    }
    let hasFiles: Bool
}
