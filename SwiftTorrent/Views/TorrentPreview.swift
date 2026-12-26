import QuickLook
import SwiftUI

/// Space shows what is in a finished torrent, as in Finder. With several selected, the arrow keys
/// in the preview go from one to the next.
struct TorrentPreview: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        @Bindable var model = model
        content
            .onKeyPress(.space) { model.quickLook(model.selectionSummary.ids) ? .handled : .ignored }
            .quickLookPreview($model.previewed, in: model.previews)
    }
}

extension AppModel {
    /// False when there is nothing to show yet.
    @discardableResult
    func quickLook(_ ids: Set<Torrent.ID>) -> Bool {
        guard !isRemote else { return false }
        previews = filteredTorrents.filter { ids.contains($0.id) }.compactMap(Self.preview(of:))
        previewed = previews.first
        return previewed != nil
    }

    /// The film and not its folder, when one file is most of the torrent. The file list is only
    /// known for the torrent in the details, so the others show their folder.
    static func preview(of torrent: Torrent) -> URL? {
        func files(_ all: [TorrentFile]) -> [TorrentFile] { all.flatMap { $0.isDirectory ? files($0.children ?? []) : [$0] } }
        var paths: [String] = []
        if let main = files(torrent.files).max(by: { $0.size < $1.size }), main.progress >= 1, main.size > torrent.size / 2 {
            paths.append((torrent.savePath as NSString).appendingPathComponent(main.relativePath))
        }
        // Files straight in the download folder have no folder of their own to show.
        if torrent.progress >= 1, torrent.contentPath != torrent.savePath { paths.append(torrent.contentPath) }
        return paths.first(where: FileManager.default.fileExists).map { URL(fileURLWithPath: $0) }
    }
}
