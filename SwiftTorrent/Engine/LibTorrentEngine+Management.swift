import Foundation

/// A move to where a torrent belongs, once it is complete.
struct FinishMove {
    let path: String
    let asked = Date.now
    /// Polls that didn't see it moving. The answer can come a little after the end.
    var quietPolls = 0
    var isRunning = true
    var failures = 0
    var nextTry = Date.distantPast

    init(path: String, failures: Int) { self.path = path; self.failures = failures }
}

/// Where torrents are kept, and what happens to them when something changes.
extension LibTorrentEngine {
    // MARK: Folders

    /// Sets where a torrent belongs. One that is still in the folder for incomplete torrents
    /// only moves when it is done.
    func move(_ hash: String, to path: String) {
        guard let torrent = byHash[hash], !path.isEmpty else { return }
        if torrent.finishPath != nil {
            organization.finishPaths[hash] = path
            updateTorrent(hash) { $0.finishPath = path; $0.couldNotMove = false }
            // A move that is under way ends first.
            finishMoves[hash]?.failures = 0
            if finishMoves[hash]?.isRunning != true {
                finishMoves[hash] = nil
                if torrent.progress >= 1 { startFinishMove(hash, from: torrent.savePath, to: path) }
            }
            saveOrganization()
            pollSoon()
        } else if torrent.savePath != path {
            bridge.setLocation(hash, path: path)
            pollSoon()
        }
    }

    /// Moves a complete torrent out of the folder for incomplete ones. Where it belongs is only forgotten
    /// when it is there: the disk may be away, or the app may quit in the middle of the move.
    func moveIfComplete(_ torrent: Torrent) {
        let hash = torrent.hash
        if torrent.state == .moving { finishMoves[hash]?.quietPolls = 0 }
        guard let path = organization.finishPaths[hash], torrent.progress >= 1,
              torrent.state.isSeeding || torrent.state == .pausedUpload else { return }
        if let last = finishMoves[hash] {
            finishMoves[hash]?.quietPolls += 1
            if last.isRunning ? last.quietPolls < 60 : last.nextTry > .now { return }
        }
        startFinishMove(hash, from: torrent.savePath, to: path)
    }

    private func startFinishMove(_ hash: String, from current: String, to path: String) {
        if (current as NSString).standardizingPath == (path as NSString).standardizingPath { return moveEnded(hash) }
        finishMoves[hash] = FinishMove(path: path, failures: finishMoves[hash]?.failures ?? 0)
        bridge.setLocation(hash, path: path)
        pollSoon()
    }

    private func moveEnded(_ hash: String) {
        organization.finishPaths[hash] = nil
        finishMoves[hash] = nil
        updateTorrent(hash) { $0.finishPath = nil; $0.couldNotMove = false }
        saveOrganization()
    }

    private func moveAnswered(_ hash: String, worked: Bool) {
        guard var move = finishMoves[hash], let path = organization.finishPaths[hash] else { return }
        if move.path != path {
            finishMoves[hash] = nil   // another folder was chosen in the meantime, so it goes on from here
        } else if worked {
            moveEnded(hash)
        } else {
            move.isRunning = false
            move.failures += 1
            // A big copy that fails at its end isn't started again right away.
            move.nextTry = .now + max(min(60 * Double(move.failures), 300), min(-3 * move.asked.timeIntervalSinceNow, 1800))
            finishMoves[hash] = move
            updateTorrent(hash) { $0.couldNotMove = true }
        }
        publish()
    }

    /// Moves a torrent under automatic management to the folder of its category.
    func relocate(_ hash: String) {
        guard organization.autoManaged.contains(hash), let torrent = byHash[hash] else { return }
        move(hash, to: folder(forCategory: torrent.category))
    }

    func setAutoManaged(_ id: Torrent.ID, enabled: Bool) {
        guard let hash = hash(for: id) else { return }
        if enabled { organization.autoManaged.insert(hash) } else { organization.autoManaged.remove(hash) }
        updateTorrent(hash) { $0.isAutoManaged = enabled }
        relocate(hash)
        changed()
    }

    // MARK: Limits and switches

    func setInactiveSeedTimeLimit(_ id: Torrent.ID, minutes: Int?) {
        guard let hash = hash(for: id) else { return }
        organization.inactiveLimits[hash] = minutes
        updateTorrent(hash) { $0.inactiveSeedTimeLimit = minutes }
        changed()
    }

    func setLimitAction(_ id: Torrent.ID, _ action: ShareLimitAction?) {
        guard let hash = hash(for: id) else { return }
        organization.limitActions[hash] = action
        updateTorrent(hash) { $0.limitAction = action }
        changed()
    }

    func setSuperSeeding(_ id: Torrent.ID, enabled: Bool) {
        guard let hash = hash(for: id) else { return }
        bridge.setSuperSeeding(hash, enabled: enabled)
        updateTorrent(hash) { $0.superSeeding = enabled }
        changed()
    }

    func setDiscovery(_ id: Torrent.ID, dht: Bool, pex: Bool, lsd: Bool) {
        guard let hash = hash(for: id) else { return }
        bridge.setDiscovery(hash, dht: dht, pex: pex, lsd: lsd)
        updateTorrent(hash) { $0.usesDHT = dht; $0.usesPeX = pex; $0.usesLSD = lsd }
        changed()
    }

    func setComment(_ id: Torrent.ID, _ comment: String) {
        guard let hash = hash(for: id) else { return }
        organization.comments[hash] = comment
        updateTorrent(hash) { $0.comment = comment }
        changed()
    }

    // MARK: Trackers, web seeds, peers

    func setTrackers(_ id: Torrent.ID, _ trackers: [TrackerEdit]) {
        command(id) { bridge.setTrackers($0, urls: trackers.map(\.url), tiers: trackers.map { NSNumber(value: $0.tier) }) }
    }

    func reannounce(_ id: Torrent.ID, trackers: [String]) {
        command(id) { bridge.reannounce($0, trackers: trackers) }
    }

    func addWebSeeds(_ id: Torrent.ID, urls: [String]) { command(id) { bridge.addWebSeeds($0, urls: urls) } }
    func removeWebSeeds(_ id: Torrent.ID, urls: [String]) { command(id) { bridge.removeWebSeeds($0, urls: urls) } }

    func addPeers(_ id: Torrent.ID, addresses: [String]) -> Int {
        hash(for: id).map { bridge.addPeers($0, addresses: addresses) } ?? 0
    }

    // MARK: Files

    func torrentData(_ id: Torrent.ID) -> Data? { hash(for: id).flatMap { bridge.torrentData($0) } }

    func webSeedsAndPieces(_ id: Torrent.ID) -> (webSeeds: [String], pieces: Data) {
        guard let hash = hash(for: id) else { return ([], Data()) }
        let detail = bridge.detail(for: hash)
        return (detail.webSeeds, detail.pieceStates)
    }

    func files(_ id: Torrent.ID) -> [EngineFile] {
        guard let hash = hash(for: id) else { return [] }
        return bridge.files(for: hash).enumerated().filter { !$0.element.isPadding }.map { index, file in
            EngineFile(index: index, path: file.path, size: file.size, progress: file.progress, priority: Self.mapPriority(file.priority))
        }
    }

    func setFilePriorities(_ id: Torrent.ID, indices: [Int], priority: FilePriority) {
        command(id) { hash in
            for index in indices { bridge.setFilePriority(hash, fileIndex: Int32(index), priority: Int32(Self.priorityValue(priority))) }
        }
    }

    func renameFile(_ id: Torrent.ID, index: Int, path: String) {
        command(id) { bridge.renameFile($0, fileIndex: Int32(index), toPath: path) }
    }

    // MARK: Metadata before adding

    func startMetadataFetch(_ magnet: String) { bridge.startMetadataFetch(magnet) }
    func metadataFile(for infoHash: String) -> String? {
        if let file = bridge.metadataFile(for: infoHash) { return file }
        // The list may have arrived already, and the next poll would be the first to notice.
        readAlerts()
        return nil
    }
    func cancelMetadataFetch(_ infoHash: String) { bridge.cancelMetadataFetch(infoHash) }

    func setSessionPaused(_ paused: Bool) { bridge.setSessionPaused(paused) }

    // MARK: Tags

    func createTag(_ name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        organization.knownTags.insert(name)
        changed()
    }

    func deleteTag(_ name: String) {
        organization.knownTags.remove(name)
        for (hash, torrent) in byHash where torrent.tags.contains(name) {
            let rest = torrent.tags.filter { $0 != name }
            organization.tags[hash] = rest.isEmpty ? nil : rest
            updateTorrent(hash) { $0.tags = rest }
        }
        changed()
    }

    func allTagNames() -> [String] { organization.knownTags.union(byHash.values.flatMap(\.tags)).sorted() }

    // MARK: Events

    func handle(_ all: [LTEvent]) {
        let events = all.filter { event in
            guard let hash = event.infoHash else { return true }
            if event.kind == .added { finished.remove(hash) }
            return event.kind != .finished || finished.insert(hash).inserted
        }
        for event in events {
            guard let hash = event.infoHash else { continue }
            switch event.kind {
            case .metadata:
                // The file list is new, so the excluded names can be left out now.
                let excluded = FileNamePatterns(TorrentSettings.excludedFileNames)
                guard !excluded.isEmpty else { break }
                for (index, file) in bridge.files(for: hash).enumerated() where excluded.matches(file.path) {
                    bridge.setFilePriority(hash, fileIndex: Int32(index), priority: 0)
                }
            case .moved: moveAnswered(hash, worked: true)
            case .moveFailed: moveAnswered(hash, worked: false)
            case .finished where TorrentSettings.recheckOnCompletion:
                if recheckedAfterCompletion.insert(hash).inserted { bridge.forceRecheck(hash) }
            default: break
            }
        }
        onEvents?(events.map { event in
            let name = event.infoHash.flatMap { organization.names[$0] } ?? event.message
            let (kind, text): (EngineEvent.Kind, String) = switch event.kind {
            case .added: (.added, name)
            case .addFailed: (.addFailed, event.message)
            case .metadata: (.metadata, name)
            case .checked: (.checked, name)
            case .finished: (.finished, name)
            case .moved: (.moved, event.message)
            case .moveFailed: (.moveFailed, event.message)
            case .error: (.error, event.message)
            case .filesLeft: (.filesLeft, event.message)
            case .peerBlocked: (.peerBlocked, event.message)
            case .externalAddress: (.externalAddress, event.message)
            default: (.log, event.message)
            }
            return EngineEvent(kind: kind, level: LogEntry.Level(rawValue: event.level.rawValue) ?? .normal,
                               hash: event.infoHash, message: text, date: event.date)
        })
    }
}
