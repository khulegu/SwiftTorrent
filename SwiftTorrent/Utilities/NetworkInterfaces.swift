import Foundation

/// The network connections this Mac has right now, with their addresses.
enum NetworkInterfaces {
    static func all() -> [(name: String, addresses: [String])] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        var found: [String: [String]] = [:]
        for entry in sequence(first: list, next: { $0?.pointee.ifa_next }) {
            guard let entry = entry?.pointee, let address = entry.ifa_addr, entry.ifa_flags & UInt32(IFF_UP) != 0,
                  [AF_INET, AF_INET6].contains(Int32(address.pointee.sa_family)) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let text = String(cString: host)
            // Link-local addresses only work inside the local network.
            if !text.hasPrefix("fe80") { found[String(cString: entry.ifa_name), default: []].append(text) }
        }
        return found.keys.sorted().map { ($0, found[$0]!) }
    }
}
