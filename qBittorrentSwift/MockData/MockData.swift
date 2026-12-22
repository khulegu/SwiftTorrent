import Foundation

/// All sample data for the UI-only build. Replacing this with a real `QBittorrentClient`
/// that returns the same models is the whole job of wiring up the backend later.
enum MockData {
    static func make() -> (torrents: [Torrent], speedHistory: [SpeedSample]) {
        let torrents = [rickAndMorty(), ubuntu(), debian()].map { torrent in
            var torrent = torrent
            torrent.pieceMap = pieceMap(progress: torrent.progress)
            torrent.availability = torrent.progress >= 1 ? 0 : 6.42
            return torrent
        }
        return (torrents: torrents, speedHistory: speedHistory())
    }

    // The torrent from the reference screenshot.
    private static func rickAndMorty() -> Torrent {
        Torrent(
            name: "Rick.and.Morty.S09E06.1080p.x265-ELiTE",
            size: 468_713_472,            // 447.0 MiB
            progress: 0.04,
            state: .downloading,
            seedsConnected: 14, seedsTotal: 632,
            peersConnected: 5, peersTotal: 295,
            downloadSpeed: 1_258_291,     // 1.2 MiB/s
            uploadSpeed: 0,
            eta: 357,
            ratio: 0.0,
            category: "Movies",
            tags: [],
            addedOn: Date(timeIntervalSinceNow: -480),
            completedOn: nil,
            savePath: "/Users/me/Downloads",
            files: [
                TorrentFile(
                    name: "Screens", size: 27_787_264, progress: 0.0,
                    priority: .skip, isDirectory: true,
                    children: [
                        TorrentFile(name: "screen01.png", size: 13_893_632, progress: 0.0, priority: .skip, isDirectory: false, children: nil, isSelected: false),
                        TorrentFile(name: "screen02.png", size: 13_893_632, progress: 0.0, priority: .skip, isDirectory: false, children: nil, isSelected: false)
                    ],
                    isSelected: false
                ),
                TorrentFile(name: "Rick.and.Morty.S09E06.1080p.x265-ELiTE.mkv", size: 468_503_757, progress: 0.037, priority: .normal, isDirectory: false, children: nil, isSelected: true),
                TorrentFile(name: "Rick.and.Morty.S09E06.1080p.x265-ELiTE.nfo", size: 1_229, progress: 0.0, priority: .skip, isDirectory: false, children: nil, isSelected: false)
            ],
            trackers: defaultTrackers(seeds: 632, leeches: 295),
            peers: samplePeers(),
            downloaded: 18_748_538,
            uploaded: 0
        )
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
            Peer(ip: "84.112.39.201", port: 51413, countryFlag: "🇦🇹", connection: "µTP", flags: "D X H E", client: "qBittorrent 5.2.1", progress: 1.0, downSpeed: 0, upSpeed: 312_000, downloaded: 0, uploaded: 4_812_000),
            Peer(ip: "203.0.113.44", port: 6881, countryFlag: "🇯🇵", connection: "BT", flags: "d X E", client: "Transmission 4.0.5", progress: 0.86, downSpeed: 0, upSpeed: 128_000, downloaded: 0, uploaded: 1_204_000),
            Peer(ip: "198.51.100.12", port: 49160, countryFlag: "🇺🇸", connection: "µTP", flags: "D X H E P", client: "Deluge 2.1.1", progress: 0.42, downSpeed: 92_000, upSpeed: 0, downloaded: 980_000, uploaded: 0),
            Peer(ip: "92.184.105.73", port: 51820, countryFlag: "🇫🇷", connection: "BT", flags: "D H E", client: "libtorrent 2.0.9", progress: 0.13, downSpeed: 41_000, upSpeed: 0, downloaded: 220_000, uploaded: 0),
            Peer(ip: "146.70.81.5", port: 6889, countryFlag: "🇳🇱", connection: "µTP", flags: "K X E", client: "qBittorrent 4.6.7", progress: 0.0, downSpeed: 0, upSpeed: 0, downloaded: 0, uploaded: 0)
        ]
    }

    private static func speedHistory() -> [SpeedSample] {
        (0..<60).map { i in
            let phase = Double(i) / 6.0
            let download = 900_000 + Int64(700_000 * (sin(phase) + 1) / 2)
            let upload = Int64(180_000 * (sin(phase / 1.7 + 1.2) + 1) / 2)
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
