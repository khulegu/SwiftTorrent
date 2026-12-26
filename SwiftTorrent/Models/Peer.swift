import Foundation

struct Peer: Identifiable {
    var ip: String
    var port: Int
    var countryFlag: String   // emoji flag
    var connection: String    // µTP / BT / WEB
    var flags: String         // libtorrent peer flags, e.g. "D X H E"
    var client: String
    var progress: Double
    var downSpeed: Int64
    var upSpeed: Int64
    var downloaded: Int64
    var uploaded: Int64

    var address: String { "\(ip):\(port)" }

    /// Stable across polls so the live peer table doesn't churn its rows each second.
    var id: String { address }
}
