import Foundation

/// Something the app is built with, or gets its pictures and data from. The texts and the versions
/// come from Licenses.txt, where a title between long dashes starts the text of a part.
struct Credit: Identifiable, Hashable {
    let name: String
    /// The short name of its license, or what it is for when it has none.
    let kind: String
    let note: String
    var site: String?
    /// An image in the assets, for a service that wants its logo shown.
    var logo: String?
    fileprivate(set) var version = ""
    fileprivate(set) var license = ""

    var id: String { name }
    var url: URL? { site.flatMap { URL(string: "https://\($0)") } }
}

enum Credits {
    static let builtWith = [
        Credit(name: "libtorrent", kind: "BSD", note: "Moves the data: peers, trackers and files.", site: "libtorrent.org"),
        Credit(name: "OpenSSL", kind: "Apache 2.0", note: "Encrypted connections.", site: "openssl.org"),
        Credit(name: "Boost", kind: "Boost 1.0", note: "Building blocks that libtorrent needs.", site: "boost.org"),
        Credit(name: "Sparkle", kind: "MIT", note: "Updates the app.", site: "sparkle-project.org"),
    ].map(withText)

    /// What the services ask to be said about them.
    static let data = [
        Credit(name: "TMDB", kind: "Films", note: "Posters of films. This product uses the TMDB API but is not endorsed or certified by TMDB.", site: "www.themoviedb.org", logo: "TMDBLogo"),
        Credit(name: "TVmaze", kind: "CC BY-SA 4.0", note: "Posters of TV shows, licensed under CC BY-SA 4.0.", site: "www.tvmaze.com"),
        Credit(name: "Steam", kind: "Games", note: "Covers of games.", site: "store.steampowered.com"),
        Credit(name: "DB-IP", kind: "CC BY 4.0", note: "The countries of peers. IP Geolocation by DB-IP, licensed under CC BY 4.0.", site: "db-ip.com"),
    ]

    static let app = withText(Credit(name: "SwiftTorrent", kind: "MIT", note: "Modelled on qBittorrent, but not made by the qBittorrent project, and with none of its code."))

    static let all = builtWith + data + [app]

    private static func withText(_ credit: Credit) -> Credit {
        var credit = credit
        // "OpenSSL 3.6.2", and "try_signal, a part of libtorrent" after libtorrent's own.
        let own = parts.filter { $0.title == credit.name || $0.title.hasPrefix(credit.name + " ") || $0.title.hasSuffix("a part of \(credit.name)") }
        credit.version = own.first.map { String($0.title.dropFirst(credit.name.count + 1)) } ?? ""
        credit.license = own.enumerated().map { $0 == 0 ? $1.text : "\($1.title)\n\n\($1.text)" }.joined(separator: "\n\n\(String(repeating: "-", count: 78))\n\n")
        return credit
    }

    private static let parts: [(title: String, text: String)] = {
        let text = Bundle.main.url(forResource: "Licenses", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        var parts: [(title: String, text: String)] = []
        for line in text.components(separatedBy: "\n") {
            if line.hasPrefix("— "), line.hasSuffix(" —") {
                parts.append((String(line.dropFirst(2).dropLast(2)), ""))
            } else if !parts.isEmpty {
                parts[parts.count - 1].text += line + "\n"
            }
        }
        return parts.map { ($0.title, $0.text.trimmingCharacters(in: .newlines)) }
    }()
}
