import Foundation

/// What kind of computer a server is, for its icon and one word in the settings.
enum RemoteKind: String, Codable, CaseIterable, Identifiable {
    case windows, mac, linux, nas, server

    var id: Self { self }

    var label: String {
        switch self {
        case .windows: "Windows PC"
        case .mac: "Mac"
        case .linux: "Linux computer"
        case .nas: "NAS"
        case .server: "Server or seedbox"
        }
    }

    /// Under its picture.
    var shortLabel: String {
        switch self {
        case .linux: "Linux"
        case .server: "Server"
        default: label
        }
    }

    /// After "qBittorrent v5.1.4".
    var place: String {
        switch self {
        case .windows: "on Windows"
        case .mac: "on a Mac"
        case .linux: "on Linux"
        case .nas: "on a NAS"
        case .server: "on a server"
        }
    }

    var symbol: String {
        switch self {
        case .windows: "pc"
        case .mac: "macmini"
        case .linux: "terminal"
        case .nas: "externaldrive.connected.to.line.below"
        case .server: "server.rack"
        }
    }

    /// `platform` comes from qBittorrent 5.0 and later. A NAS only says that it is Linux, and older
    /// versions say nothing, so the folders of the server and its names have to help. nil when
    /// nothing tells.
    init?(platform: String, paths: [String], names: [String]) {
        switch platform {
        case "windows": self = .windows; return
        case "macos": self = .mac; return
        default: break
        }
        func has(_ beginnings: [String]) -> Bool { paths.contains { path in beginnings.contains { path.hasPrefix($0) } } }
        if platform != "linux" {
            if paths.contains(where: { $0.hasPrefix("\\\\") || $0.range(of: "^[A-Za-z]:[/\\\\]", options: .regularExpression) != nil }) { self = .windows; return }
            if has(["/Users/", "/Volumes/"]) { self = .mac; return }
        }
        // Synology, QNAP, Unraid, OpenMediaVault, Western Digital.
        let isNAS = paths.contains { $0.range(of: "^/volume(USB)?[0-9]+/", options: .regularExpression) != nil }
            || has(["/var/packages/", "/share/", "/mnt/user/", "/srv/dev-disk-by", "/shares/", "/mnt/HD/"])
            || names.contains(where: Self.soundsLikeNAS)
        if isNAS { self = .nas } else if platform == "linux" || has(["/home/", "/root/", "/var/lib/", "/config/", "/downloads"]) { self = .linux } else { return nil }
    }

    /// "Home NAS" and "nas.local", but not "Nassau".
    private static func soundsLikeNAS(_ name: String) -> Bool {
        let words = name.lowercased().split { !$0.isLetter && !$0.isNumber }
        return words.contains { ["nas", "synology", "diskstation", "qnap", "myqnapcloud", "truenas", "freenas", "unraid", "openmediavault"].contains($0) }
    }
}
