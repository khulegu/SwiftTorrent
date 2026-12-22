import Foundation

/// Serves the sample data and applies edits in memory. Stands in for a real engine so the
/// UI is fully exercisable without a backend.
final class MockTorrentEngine: TorrentEngine {
    private(set) var torrents: [Torrent]
    let speedHistory: [SpeedSample]
    private(set) var stats: SessionStats

    var onChange: (() -> Void)?

    init() {
        let data = MockData.make()
        torrents = data.torrents
        speedHistory = data.speedHistory
        stats = SessionStats(
          dhtNodes: 193,
         downloadSpeed: 1_992_294,
          downloadSession: 19_084_902,
         uploadSpeed: 0, uploadSession: 0
        )
    }

    func start() { onChange?() }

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

    func remove(_ id: Torrent.ID, deleteFiles: Bool) {
        torrents.removeAll { $0.id == id }
        onChange?()
    }

    func toggleFileSelection(torrentID: Torrent.ID, fileID: TorrentFile.ID) {
        guard let index = torrents.firstIndex(where: { $0.id == torrentID }) else { return }
        Self.toggle(&torrents[index].files, target: fileID)
        onChange?()
    }

    func setAllFiles(torrentID: Torrent.ID, selected: Bool) {
        guard let index = torrents.firstIndex(where: { $0.id == torrentID }) else { return }
        Self.setAll(&torrents[index].files, selected: selected)
        onChange?()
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

    private static func setAll(_ files: inout [TorrentFile], selected: Bool) {
        for i in files.indices {
            files[i].isSelected = selected
            if files[i].children != nil {
                setAll(&files[i].children!, selected: selected)
            }
        }
    }
}
