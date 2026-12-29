import Foundation

/// All sample data for the UI-only build. Replacing this with a real `QBittorrentClient`
/// that returns the same models is the whole job of wiring up the backend later.
enum MockData {
    static func make() -> (torrents: [Torrent], speedHistory: [SpeedSample]) {
        let torrents = ([tearsOfSteel(), ubuntu(), debian()] + others()).map { torrent in
            var torrent = torrent
            torrent.pieceMap = pieceMap(progress: torrent.progress)
            torrent.availability = torrent.progress >= 1 ? 0 : 6.42
            fillDetails(&torrent)
            return torrent
        }
        return (torrents: torrents, speedHistory: speedHistory())
    }

    /// What the General tab shows.
    private static func fillDetails(_ torrent: inout Torrent) {
        guard torrent.size > 0 else { return }
        torrent.pieceLength = torrent.size > 4_000_000_000 ? 8 << 20 : 2 << 20
        torrent.pieceCount = Int((torrent.size + torrent.pieceLength - 1) / torrent.pieceLength)
        torrent.piecesHave = Int(Double(torrent.pieceCount) * torrent.progress)
        torrent.createdBy = "SwiftTorrent"
        torrent.creationDate = torrent.addedOn.addingTimeInterval(-90_000)
        torrent.connectionsCurrent = torrent.seedsConnected + torrent.peersConnected
        torrent.connectionsLimit = 100
        torrent.activeTime = max(0, Int(-torrent.addedOn.timeIntervalSinceNow))
        torrent.sessionDownloaded = torrent.downloadSpeed > 0 ? torrent.downloaded : 0
        torrent.sessionUploaded = torrent.uploadSpeed > 0 ? torrent.uploaded : 0
    }

    /// QBT_MOCK_COUNT=5000 fills the list with this many, to test the speed.
    static func many(_ count: Int) -> [Torrent] {
        let samples = make().torrents
        return (0..<count).map { index in
            let sample = samples[index % samples.count]
            var torrent = Torrent(name: "\(sample.name) \(index + 1)", size: sample.size + Int64(index) * 1_000_003, progress: sample.progress, state: sample.state,
                                  seedsConnected: sample.seedsConnected, seedsTotal: sample.seedsTotal, peersConnected: sample.peersConnected, peersTotal: sample.peersTotal,
                                  downloadSpeed: 0, uploadSpeed: 0, eta: sample.eta, ratio: Double(index % 400) / 100,
                                  category: sample.category, tags: sample.tags, addedOn: sample.addedOn.addingTimeInterval(-Double(index) * 600), completedOn: sample.completedOn,
                                  savePath: sample.savePath, files: sample.files, trackers: sample.trackers, peers: sample.peers,
                                  downloaded: sample.downloaded, uploaded: sample.uploaded)
            torrent.queuePosition = sample.queuePosition
            return torrent
        }
    }

    // Only films, systems and games that everybody may share: these names are also in pictures of the app.
    private static func tearsOfSteel() -> Torrent {
        let name = "Tears.of.Steel.2012.2160p.WEB-DL.DDP5.1.HDR10.x265.10bit-VODO"
        func part(_ name: String, _ size: Int64, _ progress: Double, taken: Bool = true) -> TorrentFile {
            TorrentFile(name: name, size: size, progress: progress, priority: taken ? .normal : .skip, isDirectory: false, children: nil, isSelected: taken)
        }
        func folder(_ name: String, _ files: [TorrentFile], _ progress: Double, taken: Bool = true) -> TorrentFile {
            TorrentFile(name: name, size: files.reduce(0) { $0 + $1.size }, progress: progress, priority: taken ? .normal : .skip, isDirectory: true, children: files, isSelected: taken)
        }
        var torrent = Torrent(
            name: name,
            size: 6_871_947_674,          // 6.4 GiB
            progress: 0.38,
            state: .downloading,
            seedsConnected: 14, seedsTotal: 632,
            peersConnected: 5, peersTotal: 295,
            downloadSpeed: 9_017_754,     // 8.6 MiB/s
            uploadSpeed: 419_840,
            eta: 472,
            ratio: 0.12,
            category: "Movies",
            tags: ["4K"],
            addedOn: Date(timeIntervalSinceNow: -480),
            completedOn: nil,
            savePath: "/Users/me/Downloads",
            files: [
                part(name + ".mkv", 6_643_777_536, 0.37),
                part("Soundtrack.flac", 221_669_376, 0.82),
                folder("Subtitles", [part("Tears.of.Steel.en.srt", 9_830, 1), part("Tears.of.Steel.de.srt", 10_342, 1), part("Tears.of.Steel.es.srt", 9_984, 0, taken: false)], 0.67),
                folder("Screens", [part("screen01.png", 3_145_728, 0, taken: false), part("screen02.png", 3_318_732, 0, taken: false)], 0, taken: false),
                part("Tears.of.Steel.nfo", 4_198, 1)
            ],
            trackers: defaultTrackers(seeds: 632, leeches: 295),
            peers: samplePeers(),
            downloaded: 2_611_340_116,
            uploaded: 313_360_814
        )
        torrent.queuePosition = 0
        return torrent
    }

    private static func ubuntu() -> Torrent {
        Torrent(
            name: "ubuntu-24.04.1-desktop-amd64.iso",
            size: 6_335_076_761,          // ~5.9 GiB
            progress: 1.0,
            state: .uploading,
            seedsConnected: 0, seedsTotal: 4_120,
            peersConnected: 9, peersTotal: 286,
            downloadSpeed: 0,
            uploadSpeed: 734_003,         // ~0.7 MiB/s
            eta: nil,
            ratio: 2.34,
            category: "",
            tags: ["linux"],
            addedOn: Date(timeIntervalSinceNow: -864_000),
            completedOn: Date(timeIntervalSinceNow: -820_000),
            savePath: "/Users/me/Downloads",
            files: [
                TorrentFile(name: "ubuntu-24.04.1-desktop-amd64.iso", size: 6_335_076_761, progress: 1.0, priority: .normal, isDirectory: false, children: nil, isSelected: true)
            ],
            trackers: defaultTrackers(seeds: 4_120, leeches: 286),
            peers: samplePeers(),
            downloaded: 6_335_076_761,
            uploaded: 14_824_080_000
        )
    }

    private static func debian() -> Torrent {
        Torrent(
            name: "debian-12.5.0-amd64-DVD-1.iso",
            size: 3_972_844_748,          // ~3.7 GiB
            progress: 0.64,
            state: .pausedDownload,
            seedsConnected: 0, seedsTotal: 51,
            peersConnected: 0, peersTotal: 18,
            downloadSpeed: 0,
            uploadSpeed: 0,
            eta: nil,
            ratio: 0.12,
            category: "",
            tags: [],
            addedOn: Date(timeIntervalSinceNow: -172_800),
            completedOn: nil,
            savePath: "/Users/me/Downloads",
            files: [
                TorrentFile(name: "debian-12.5.0-amd64-DVD-1.iso", size: 3_972_844_748, progress: 0.64, priority: .normal, isDirectory: false, children: nil, isSelected: true)
            ],
            trackers: defaultTrackers(seeds: 51, leeches: 18),
            peers: [],
            downloaded: 2_542_620_638,
            uploaded: 305_114_476
        )
    }

    /// One for each state that the three above don't have, added on different days.
    private static func others() -> [Torrent] {
        [
            other("0ad-0.27.0-macos-aarch64.dmg", .downloading, 1_610_612_736, 0.72, days: 0.1, category: "Games", down: 3_040_870, up: 209_920, eta: 148),
            other("Sintel.2010.Remastered.2160p.UHD.BluRay.x265.10bit.HDR-ORCA", .uploading, 2_576_980_378, 1, days: 5, category: "Movies", up: 1_468_006),
            other("Spring.2019.2160p.WEB-DL.DDP5.1.HDR.x265.10bit-BLENDER", .downloading, 1_932_735_283, 0.83, days: 0.2, category: "Movies", down: 2_202_009, up: 157_286, eta: 149),
            other("Night.of.the.Living.Dead.1968.1080p.BluRay.FLAC1.0.x264-VODO", .stalledUploading, 9_019_431_321, 1, days: 9, category: "Movies"),
            other("Big Buck Bunny (2008) [2160p] [60fps] [BluRay] [x265] [10bit]", .uploading, 1_073_741_824, 1, days: 14, category: "Movies", up: 943_718),
            other("Charade.1963.Criterion.1080p.BluRay.DTS.x264-VODO", .queuedDownload, 8_160_437_862, 0, days: 2, category: "Movies"),
            other("Cosmos.Laundromat.2015.1080p.BluRay.x264", .stalledDownloading, 2_362_232_012, 0.09, days: 1, category: "Movies"),
            other("blender-4.3-benchmark-scenes", .queuedDownload, 15_891_378_995, 0, days: 3, category: "Software"),
            other("Agent 327, Operation Barbershop", .downloadingMetadata, 0, 0, days: 0, category: "Movies"),
            other("Pioneer.One.S01.COMPLETE.720p.x264-VODO", .error, 4_509_715_660, 0.61, days: 12, category: "TV Shows"),
            other("archlinux-2026.12.01-x86_64.iso", .stalledUploading, 1_288_490_188, 1, days: 22),
            other("libreoffice-25.2-macos.dmg", .queuedUpload, 322_122_547, 1, days: 40, category: "Software"),
            other("nixos-26.05-graphical-x86_64.iso", .checking, 3_328_599_654, 0.47, days: 75),
            other("gimp-3.0-user-manual", .moving, 214_748_364, 1, days: 120, category: "Software"),
            other("Elephants.Dream.2006.1080p", .completed, 858_993_459, 1, days: 500, category: "Movies"),
            other("Caminandes.S01.1080p.WEB", .pausedUpload, 536_870_912, 1, days: 900, category: "TV Shows")
        ]
    }

    private static func other(_ name: String, _ state: TorrentState, _ size: Int64, _ progress: Double, days: Double, category: String = "", down: Int64 = 0, up: Int64 = 0, eta: Int? = nil) -> Torrent {
        Torrent(
            name: name, size: size, progress: progress, state: state,
            seedsConnected: down > 0 ? 31 : 0, seedsTotal: 40 + Int(days), peersConnected: state == .downloadingMetadata ? 2 : up > 0 ? 6 : 0, peersTotal: 7,
            downloadSpeed: down, uploadSpeed: up, eta: eta, ratio: progress * days / 40,
            category: category, tags: [], addedOn: Date(timeIntervalSinceNow: -days * 86_400), completedOn: nil,
            savePath: "/Users/me/Downloads",
            files: [TorrentFile(name: name, size: size, progress: progress, priority: .normal, isDirectory: false, children: nil, isSelected: true)],
            trackers: defaultTrackers(seeds: 40, leeches: 7), peers: [],
            downloaded: Int64(Double(size) * progress), uploaded: 0
        )
    }

    private static func defaultTrackers(seeds: Int, leeches: Int) -> [TrackerInfo] {
        [
            TrackerInfo(tier: "", url: "** [DHT] **", status: .working, message: ""),
            TrackerInfo(tier: "", url: "** [PeX] **", status: .working, message: ""),
            TrackerInfo(tier: "", url: "** [LSD] **", status: .working, message: ""),
            TrackerInfo(tier: "0", url: "udp://tracker.opentrackr.org:1337/announce", status: .working, seeds: seeds, leeches: leeches, downloaded: 318, message: ""),
            TrackerInfo(tier: "1", url: "udp://open.demonii.com:1337/announce", status: .updating, message: ""),
            TrackerInfo(tier: "2", url: "udp://exodus.desync.com:6969/announce", status: .notWorking, message: "Connection timed out")
        ]
    }

    /// Pieces as a real download leaves them: a solid run, scattered pieces, a few in flight.
    private static func pieceMap(progress: Double, count: Int = 900) -> PieceMap {
        let states = (0..<count).map { i -> UInt8 in
            let place = Double(i) / Double(count)
            if progress >= 1 || place < progress * 0.6 { return 1 }
            if (i * 7919) % 1000 < Int(progress * 450) { return 1 }
            return i % 97 == 0 ? 2 : 0
        }
        let peers = (0..<count).map { UInt8(8 + 6 * sin(Double($0) / 40) + 3 * sin(Double($0) / 7)) }
        return PieceMap(states: Data(states), peers: progress >= 1 ? Data() : Data(peers))
    }

    private static func samplePeers() -> [Peer] {
        [
            Peer(ip: "192.0.2.201", port: 51413, countryFlag: "🇦🇹", connection: "µTP", flags: "D X H E", client: "qBittorrent 5.2.1", progress: 1.0, downSpeed: 0, upSpeed: 312_000, downloaded: 0, uploaded: 4_812_000),
            Peer(ip: "203.0.113.44", port: 6881, countryFlag: "🇯🇵", connection: "BT", flags: "d X E", client: "Transmission 4.0.5", progress: 0.86, downSpeed: 0, upSpeed: 128_000, downloaded: 0, uploaded: 1_204_000),
            Peer(ip: "198.51.100.12", port: 49160, countryFlag: "🇺🇸", connection: "µTP", flags: "D X H E P", client: "Deluge 2.1.1", progress: 0.42, downSpeed: 5_410_000, upSpeed: 0, downloaded: 980_000, uploaded: 0),
            Peer(ip: "198.51.100.73", port: 51820, countryFlag: "🇫🇷", connection: "BT", flags: "D H E", client: "libtorrent 2.0.9", progress: 0.13, downSpeed: 3_607_000, upSpeed: 0, downloaded: 220_000, uploaded: 0),
            Peer(ip: "203.0.113.5", port: 6889, countryFlag: "🇳🇱", connection: "µTP", flags: "K X E", client: "qBittorrent 4.6.7", progress: 0.0, downSpeed: 0, upSpeed: 0, downloaded: 0, uploaded: 0)
        ]
    }

    private static func speedHistory() -> [SpeedSample] {
        (0..<60).map { i in
            let phase = Double(i) / 6.0
            let download = 8_800_000 + Int64(3_600_000 * (sin(phase) + 1) / 2)
            let upload = 1_500_000 + Int64(1_300_000 * (sin(phase / 1.7 + 1.2) + 1) / 2)
            return SpeedSample(secondsAgo: 59 - i, download: download, upload: upload)
        }
    }
}

extension AppModel {
    /// For previews of what shows the selected torrent.
    static func withSelection() -> AppModel {
        let model = AppModel()
        model.selection = Set(model.torrents.prefix(1).map(\.id))
        return model
    }
}
