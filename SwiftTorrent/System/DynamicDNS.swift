import Foundation

/// Tells a dynamic DNS service about this Mac's address on the internet.
@MainActor
enum DynamicDNS {
    static let passwordItem = "dyndns"
    static let services = [("No-IP", "https://dynupdate.no-ip.com/nic/update"), ("DynDNS", "https://members.dyndns.org/nic/update")]
    private static var sent: String?

    static func addressChanged(_ address: String) {
        guard TorrentSettings.flag("dyndnsEnabled", false) else { return }
        let host = TorrentSettings.text("dyndnsHost"), user = TorrentSettings.text("dyndnsUser")
        guard !host.isEmpty, !user.isEmpty, address.contains("."), sent != host + address,
              let service = services.indices.contains(TorrentSettings.number("dyndnsService", 0)) ? services[TorrentSettings.number("dyndnsService", 0)] : nil,
              var url = URLComponents(string: service.1) else { return }
        sent = host + address
        url.queryItems = [URLQueryItem(name: "hostname", value: host), URLQueryItem(name: "myip", value: address)]
        var request = URLRequest(url: url.url!)
        let login = Data("\(user):\(Keychain.password(passwordItem) ?? "")".utf8).base64EncodedString()
        request.setValue("Basic \(login)", forHTTPHeaderField: "Authorization")
        request.setValue("SwiftTorrent/1.0", forHTTPHeaderField: "User-Agent")
        Task {
            let answer = (try? await URLSession.shared.data(for: request)).map { String(decoding: $0.0, as: UTF8.self) } ?? "no answer"
            let worked = answer.hasPrefix("good") || answer.hasPrefix("nochg")
            AppModel.shared.log(worked ? "\(host) now points to \(address)." : "\(service.0) refused the new address: \(answer.prefix(60))", worked ? .info : .warning)
        }
    }
}
