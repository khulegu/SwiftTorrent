import Foundation

/// The choices in Settings that go straight to libtorrent, by libtorrent's own names.
enum SessionSettings {
    static func all() -> [String: Any] {
        var settings: [String: Any] = [:]
        settings.merge(listening()) { $1 }
        settings.merge(proxy()) { $1 }

        let peers = TorrentSettings.peerProtocol
        for direction in ["incoming", "outgoing"] {
            settings["enable_\(direction)_tcp"] = peers != 2
            settings["enable_\(direction)_utp"] = peers != 1
        }
        settings["apply_ip_filter_to_trackers"] = TorrentSettings.ipFilterTrackers

        settings["dont_count_slow_torrents"] = TorrentSettings.ignoreSlowTorrents
        settings["inactive_down_rate"] = max(0, min(TorrentSettings.slowDownloadKiB, 1_000_000)) * 1024
        settings["inactive_up_rate"] = max(0, min(TorrentSettings.slowUploadKiB, 1_000_000)) * 1024
        settings["auto_manage_startup"] = max(1, min(TorrentSettings.slowSeconds, 86400))

        if TorrentSettings.flag("i2pEnabled", false) {
            settings["i2p_hostname"] = TorrentSettings.text("i2pHost").isEmpty ? "127.0.0.1" : TorrentSettings.text("i2pHost")
            settings["i2p_port"] = TorrentSettings.number("i2pPort", 7656)
            settings["allow_i2p_mixed"] = TorrentSettings.flag("i2pMixed", false)
        } else {
            settings["i2p_hostname"] = ""
        }

        // Both on by default in qBittorrent, unlike libtorrent.
        settings["announce_to_all_tiers"] = true
        for setting in AdvancedSetting.all {
            if let value = setting.stored { settings[setting.name] = value } else if let value = setting.usual { settings[setting.name] = value }
        }
        return settings
    }

    /// A random port is chosen once per launch, so that changing another setting doesn't move it.
    private static let randomPort = Int.random(in: 49152...65535)
    static var port: Int { TorrentSettings.randomPort ? randomPort : TorrentSettings.listenPort }

    private static func listening() -> [String: Any] {
        let interface = TorrentSettings.networkInterface, address = TorrentSettings.networkAddress
        let port = max(0, min(port, 65535))
        let host: String? = !address.isEmpty ? (address.contains(":") ? "[\(address)]" : address) : interface.isEmpty ? nil : interface
        return ["listen_interfaces": host.map { "\($0):\(port)" } ?? "0.0.0.0:\(port),[::]:\(port)",
                // Keeps traffic off the other connections when a VPN's one goes away.
                "outgoing_interfaces": !address.isEmpty ? address : interface]
    }

    private static func proxy() -> [String: Any] {
        guard let proxy = ProxyConfiguration.current, proxy.forBitTorrent else { return ["proxy_type": 0, "proxy_hostname": ""] }
        let login = !proxy.user.isEmpty
        let type = switch proxy.kind {
        case .socks4: 1
        case .socks5: login ? 3 : 2
        case .http: login ? 5 : 4
        }
        return ["proxy_type": type, "proxy_hostname": proxy.host, "proxy_port": proxy.port,
                "proxy_username": proxy.user, "proxy_password": proxy.password,
                "proxy_peer_connections": proxy.forPeers, "proxy_tracker_connections": true,
                "proxy_hostnames": proxy.resolvesNames]
    }
}

struct ProxyConfiguration {
    enum Kind: Int, CaseIterable, Identifiable {
        case socks4 = 1, socks5, http
        var id: Int { rawValue }
        var label: String { switch self { case .socks4: "SOCKS4"; case .socks5: "SOCKS5"; case .http: "HTTP" } }
    }
    static let passwordItem = "proxy"

    var kind: Kind
    var host: String
    var port: Int
    var user: String
    var password: String
    var resolvesNames: Bool
    var forBitTorrent: Bool
    var forPeers: Bool
    var forRSS: Bool
    var forGeneral: Bool

    static var current: ProxyConfiguration? {
        guard let kind = Kind(rawValue: TorrentSettings.number("proxyType", 0)), !TorrentSettings.text("proxyHost").isEmpty else { return nil }
        let login = TorrentSettings.flag("proxyLogin", false) && kind != .socks4
        return ProxyConfiguration(kind: kind, host: TorrentSettings.text("proxyHost"), port: TorrentSettings.number("proxyPort", 8080),
                                  user: login ? TorrentSettings.text("proxyUser") : "",
                                  password: login ? Keychain.password(passwordItem) ?? "" : "",
                                  resolvesNames: TorrentSettings.flag("proxyHostnames", true),
                                  forBitTorrent: TorrentSettings.flag("proxyBitTorrent", true),
                                  forPeers: TorrentSettings.flag("proxyPeers", true),
                                  forRSS: TorrentSettings.flag("proxyRSS", true),
                                  forGeneral: TorrentSettings.flag("proxyGeneral", true))
    }

    /// A session for the app's own downloads: torrent files, feeds, lists.
    static func session(for use: (ProxyConfiguration) -> Bool) -> URLSession {
        guard let proxy = current, use(proxy) else { return .shared }
        let configuration = URLSessionConfiguration.default
        configuration.httpCookieStorage = .shared
        switch proxy.kind {
        case .http:
            configuration.connectionProxyDictionary = ["HTTPEnable": 1, "HTTPProxy": proxy.host, "HTTPPort": proxy.port,
                                                       "HTTPSEnable": 1, "HTTPSProxy": proxy.host, "HTTPSPort": proxy.port,
                                                       kCFProxyUsernameKey as String: proxy.user, kCFProxyPasswordKey as String: proxy.password]
        case .socks4, .socks5:
            configuration.connectionProxyDictionary = ["SOCKSEnable": 1, "SOCKSProxy": proxy.host, "SOCKSPort": proxy.port,
                                                       kCFStreamPropertySOCKSUser as String: proxy.user,
                                                       kCFStreamPropertySOCKSPassword as String: proxy.password]
        }
        return URLSession(configuration: configuration)
    }

    /// The same for a program that reads the usual environment variables.
    var url: String {
        let scheme = switch kind { case .socks4: "socks4"; case .socks5: resolvesNames ? "socks5h" : "socks5"; case .http: "http" }
        var parts = URLComponents()
        parts.scheme = scheme
        parts.host = host
        parts.port = port
        if !user.isEmpty { parts.user = user; parts.password = password }
        return parts.string ?? ""
    }
}

/// libtorrent's finer settings, as qBittorrent's "Advanced" page lists them.
struct AdvancedSetting: Identifiable {
    enum Kind {
        case toggle
        case number(ClosedRange<Int>, unit: String)
        case choice([(Int, String)])
        case text
    }
    let name: String
    let label: String
    let kind: Kind
    /// qBittorrent's default where it differs from libtorrent's.
    var usual: Any?

    var id: String { name }
    var key: String { "advanced." + name }
    var stored: Any? { UserDefaults.standard.object(forKey: key) }
    var defaultValue: Any? { usual ?? LTEngineBridge.defaultValue(forSetting: name) }

    static var all: [AdvancedSetting] { groups.flatMap(\.settings) }

    static let groups: [(title: String, settings: [AdvancedSetting])] = [
        ("Trackers", [
            .init(name: "announce_to_all_trackers", label: "Announce to all trackers in a tier", kind: .toggle),
            .init(name: "announce_to_all_tiers", label: "Announce to all tiers", kind: .toggle, usual: true),
            .init(name: "max_concurrent_http_announces", label: "Announces at the same time", kind: .number(1...10_000, unit: "")),
            .init(name: "stop_tracker_timeout", label: "Wait for trackers when stopping", kind: .number(0...300, unit: "s")),
            .init(name: "validate_https_trackers", label: "Check the certificates of HTTPS trackers", kind: .toggle),
            .init(name: "ssrf_mitigation", label: "Protect services on this network (SSRF)", kind: .toggle),
            .init(name: "allow_idna", label: "Allow international domain names", kind: .toggle),
        ]),
        ("Connections", [
            .init(name: "allow_multiple_connections_per_ip", label: "Several connections from one address", kind: .toggle),
            .init(name: "no_connect_privileged_ports", label: "Never connect to ports below 1024", kind: .toggle),
            .init(name: "connection_speed", label: "New connections per second", kind: .number(1...1000, unit: "")),
            .init(name: "listen_queue_size", label: "Waiting incoming connections", kind: .number(1...1000, unit: "")),
            .init(name: "outgoing_port", label: "First outgoing port (0 = any)", kind: .number(0...65535, unit: "")),
            .init(name: "num_outgoing_ports", label: "Number of outgoing ports", kind: .number(0...65535, unit: "")),
            .init(name: "upnp_lease_duration", label: "Router port lease (0 = permanent)", kind: .number(0...604_800, unit: "s")),
            .init(name: "peer_dscp", label: "Type of service (DSCP) for peers", kind: .number(0...63, unit: "")),
            .init(name: "mixed_mode_algorithm", label: "When TCP and \u{00B5}TP compete", kind: .choice([(0, "Prefer TCP"), (1, "Share evenly")])),
            .init(name: "dht_bootstrap_nodes", label: "DHT starting points", kind: .text),
        ]),
        ("Uploading", [
            .init(name: "choking_algorithm", label: "Upload slots", kind: .choice([(0, "Fixed number"), (2, "By upload speed")])),
            .init(name: "seed_choking_algorithm", label: "Who gets the slots when seeding",
                  kind: .choice([(0, "Take turns"), (1, "Fastest upload"), (2, "Anti-leech")])),
            .init(name: "send_buffer_watermark", label: "Send buffer, high mark", kind: .number(1...1_073_741_824, unit: "bytes")),
            .init(name: "send_buffer_low_watermark", label: "Send buffer, low mark", kind: .number(1...1_073_741_824, unit: "bytes")),
            .init(name: "send_buffer_watermark_factor", label: "Send buffer factor", kind: .number(1...10_000, unit: "%")),
            .init(name: "recv_socket_buffer_size", label: "Socket receive buffer (0 = system)", kind: .number(0...1_073_741_824, unit: "bytes")),
            .init(name: "send_socket_buffer_size", label: "Socket send buffer (0 = system)", kind: .number(0...1_073_741_824, unit: "bytes")),
        ]),
        ("Downloading", [
            .init(name: "max_out_request_queue", label: "Requests waiting at one peer", kind: .number(1...10_000, unit: "")),
            .init(name: "request_queue_time", label: "Length of the request queue", kind: .number(1...60, unit: "s")),
            .init(name: "peer_turnover", label: "Peers replaced at a time", kind: .number(0...100, unit: "%")),
            .init(name: "peer_turnover_cutoff", label: "Replace when this full", kind: .number(0...100, unit: "%")),
            .init(name: "peer_turnover_interval", label: "Replace every", kind: .number(30...3600, unit: "s")),
        ]),
        ("Disk", [
            .init(name: "aio_threads", label: "Disk threads", kind: .number(1...256, unit: "")),
            .init(name: "hashing_threads", label: "Checking threads", kind: .number(1...256, unit: "")),
            .init(name: "file_pool_size", label: "Open files", kind: .number(1...100_000, unit: "")),
            .init(name: "checking_mem_usage", label: "Memory while checking", kind: .number(1...65_536, unit: "× 16 KiB")),
            .init(name: "disk_io_read_mode", label: "Reading uses the system cache", kind: .choice([(0, "Yes"), (2, "No")])),
            .init(name: "disk_io_write_mode", label: "Writing uses the system cache", kind: .choice([(0, "Yes"), (2, "No"), (3, "Write straight through")])),
        ]),
    ]
}
