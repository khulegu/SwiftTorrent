import Foundation

/// A qBittorrent on another computer, controlled over its web interface. Its password is in the
/// Keychain, not here.
struct RemoteServer: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = ""
    /// As typed: "nas.local:8080" or "https://example.com/qbittorrent".
    var address = ""
    var user = ""
    /// Signs in with an API key (qBittorrent 5.2 and later) instead of a user name and password.
    var usesAPIKey = false
    /// SHA-256 of a certificate accepted by hand, for a server that signs its own.
    var trustedCertificate: String?
    /// Chosen by hand, nil for the one that was found.
    var chosenKind: RemoteKind?
    /// What the server told at the last connection. Kept, so that the icon is right without one.
    var foundKind: RemoteKind?

    var kind: RemoteKind? { chosenKind ?? foundKind }
    var symbol: String { (kind ?? .server).symbol }
    var displayName: String { name.isEmpty ? url?.host() ?? address : name }
    var keychainItem: String { "server-\(id.uuidString)" }

    /// The address with everything filled in, nil when it can't be one. Without a scheme it is
    /// http in the local network, as qBittorrent has it by default, and https anywhere else.
    var url: URL? {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") {
            guard let host = URLComponents(string: "http://" + text)?.host else { return nil }
            text = (Self.isLocal(host) ? "http://" : "https://") + text
        }
        guard var parts = URLComponents(string: text), let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              parts.host?.isEmpty == false else { return nil }
        parts.scheme = scheme
        parts.user = nil
        parts.password = nil
        parts.query = nil
        parts.fragment = nil
        while parts.path.hasSuffix("/") { parts.path.removeLast() }
        return parts.url
    }

    /// Whether anybody on the way to the server can read the password.
    var isUnprotected: Bool {
        guard let url, url.scheme == "http", let host = url.host() else { return false }
        return !Self.isLocal(host)
    }

    /// This Mac, the local network, or a private network such as Tailscale.
    static func isLocal(_ host: String) -> Bool {
        let host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if host.contains(":") {
            return host == "::1" || ["fc", "fd", "fe8", "fe9", "fea", "feb"].contains { host.hasPrefix($0) }
        }
        let numbers = host.split(separator: ".", omittingEmptySubsequences: false).map { UInt8($0) }
        if numbers.count == 4, let a = numbers[0], let b = numbers[1], numbers[2] != nil, numbers[3] != nil {
            return a == 127 || a == 10 || (a == 192 && b == 168) || (a == 172 && (16...31).contains(b))
                || (a == 169 && b == 254) || (a == 100 && (64...127).contains(b))
        }
        return !host.contains(".") || [".local", ".lan", ".home", ".internal", ".home.arpa", ".localhost", ".ts.net"].contains { host.hasSuffix($0) }
    }
}
