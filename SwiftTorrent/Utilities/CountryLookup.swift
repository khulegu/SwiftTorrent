import Foundation
import Network

/// Tells which country an address is in, from DB-IP's free list. The file is in MaxMind's
/// format: a binary tree over the bits of the address, then the records it points to.
final class CountryDatabase {
    private let data: Data
    private let nodeCount: Int
    private let recordSize: Int
    private let ipVersion: Int
    private let dataStart: Int
    private var cache: [String: String] = [:]

    init?(url: URL) {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        let marker = Data([0xAB, 0xCD, 0xEF]) + Data("MaxMind.com".utf8)
        guard let found = data.range(of: marker, options: .backwards) else { return nil }
        self.data = data
        guard let info = Self.decode(data, at: found.upperBound, base: found.upperBound)?.value as? [String: Any],
              let nodes = info["node_count"] as? Int, let size = info["record_size"] as? Int, [24, 28, 32].contains(size) else { return nil }
        nodeCount = nodes
        recordSize = size
        ipVersion = info["ip_version"] as? Int ?? 6
        dataStart = nodes * size / 4 + 16
        guard dataStart < data.count else { return nil }
    }

    /// The two-letter code, or "" when it isn't known.
    func country(of address: String) -> String {
        if let known = cache[address] { return known }
        var bits: [UInt8]
        if let v4 = IPv4Address(address) {
            bits = (ipVersion == 6 ? [UInt8](repeating: 0, count: 12) : []) + [UInt8](v4.rawValue)
        } else if let v6 = IPv6Address(address), ipVersion == 6 {
            bits = v6.asIPv4.map { [UInt8](repeating: 0, count: 12) + [UInt8]($0.rawValue) } ?? [UInt8](v6.rawValue)
        } else {
            return ""
        }
        var node = 0
        search: for byte in bits {
            for shift in stride(from: 7, through: 0, by: -1) {
                node = child(of: node, right: (byte >> shift) & 1 == 1)
                if node >= nodeCount { break search }
            }
        }
        var code = ""
        if node > nodeCount, let record = Self.decode(data, at: dataStart + node - nodeCount - 16, base: dataStart)?.value as? [String: Any] {
            code = (record["country"] as? [String: Any])?["iso_code"] as? String ?? ""
        }
        if cache.count > 20_000 { cache.removeAll() }
        cache[address] = code
        return code
    }

    private func child(of node: Int, right: Bool) -> Int {
        let start = data.startIndex + node * recordSize / 4
        func byte(_ i: Int) -> Int { Int(data[start + i]) }
        switch recordSize {
        case 24: let o = right ? 3 : 0; return byte(o) << 16 | byte(o + 1) << 8 | byte(o + 2)
        case 28: return right ? (byte(3) & 0x0F) << 24 | byte(4) << 16 | byte(5) << 8 | byte(6)
                              : (byte(3) & 0xF0) << 20 | byte(0) << 16 | byte(1) << 8 | byte(2)
        default: let o = right ? 4 : 0; return byte(o) << 24 | byte(o + 1) << 16 | byte(o + 2) << 8 | byte(o + 3)
        }
    }

    /// Reads one value and says where the next one starts.
    private static func decode(_ data: Data, at offset: Int, base: Int, depth: Int = 0) -> (value: Any, next: Int)? {
        guard offset >= 0, offset < data.count, depth < 32 else { return nil }
        let start = data.startIndex
        var i = offset
        func byte() -> Int? { guard i < data.count else { return nil }; defer { i += 1 }; return Int(data[start + i]) }
        guard let control = byte() else { return nil }
        var type = control >> 5
        if type == 1 {   // a pointer into the data section
            let sizeBits = (control >> 3) & 3
            var pointer = sizeBits == 3 ? 0 : control & 7
            for _ in 0...sizeBits { guard let b = byte() else { return nil }; pointer = pointer << 8 | b }
            pointer += [0, 2048, 526_336, 0][sizeBits]
            guard let target = decode(data, at: base + pointer, base: base, depth: depth + 1) else { return nil }
            return (target.value, i)
        }
        if type == 0 { guard let extra = byte() else { return nil }; type = 7 + extra }
        var size = control & 0x1F
        if size >= 29 && type != 1 {
            let extraBytes = size - 28
            var extra = 0
            for _ in 0..<extraBytes { guard let b = byte() else { return nil }; extra = extra << 8 | b }
            size = [29, 285, 65_821][extraBytes - 1] + extra
        }
        switch type {
        case 7:
            var map: [String: Any] = [:]
            for _ in 0..<size {
                guard let key = decode(data, at: i, base: base, depth: depth + 1), let name = key.value as? String,
                      let value = decode(data, at: key.next, base: base, depth: depth + 1) else { return nil }
                map[name] = value.value
                i = value.next
            }
            return (map, i)
        case 11:
            var list: [Any] = []
            for _ in 0..<size {
                guard let value = decode(data, at: i, base: base, depth: depth + 1) else { return nil }
                list.append(value.value)
                i = value.next
            }
            return (list, i)
        case 14: return (size != 0, i)
        default:
            guard i + size <= data.count else { return nil }
            let bytes = data[(start + i)..<(start + i + size)]
            if type == 2 { return (String(decoding: bytes, as: UTF8.self), i + size) }
            if [5, 6, 8, 9].contains(type) { return (bytes.reduce(0) { ($0 << 8) &+ Int($1) }, i + size) }
            return (Data(bytes), i + size)
        }
    }

    static func flag(_ code: String) -> String {
        guard code.count == 2 else { return "" }
        return String(String.UnicodeScalarView(code.uppercased().unicodeScalars.compactMap { Unicode.Scalar(127_397 + $0.value) }))
    }
}

/// Keeps the list up to date. A new one comes out every month.
@MainActor
final class CountryLookup {
    static let shared = CountryLookup()
    private var database: CountryDatabase?
    private var isBusy = false
    private var file: URL { AppFolders.data.appendingPathComponent("dbip-country-lite.mmdb") }

    static var isEnabled: Bool { TorrentSettings.flag("showPeerCountries", false) }

    func flag(for address: String) -> (flag: String, name: String) {
        guard Self.isEnabled, let code = database?.country(of: address), !code.isEmpty else { return ("", "") }
        return (CountryDatabase.flag(code), Locale.current.localizedString(forRegionCode: code) ?? code)
    }

    func prepare() {
        guard Self.isEnabled, !isBusy else { return }
        if database == nil { database = CountryDatabase(url: file) }
        let changed = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
        if let changed, database != nil, changed.timeIntervalSinceNow > -30 * 86400 { return }
        let month = Date.now.formatted(.iso8601.year().month().dateSeparator(.dash))
        guard let url = URL(string: "https://download.db-ip.com/free/dbip-country-lite-\(month).mmdb.gz") else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                let (data, response) = try await ProxyConfiguration.session(for: \.forGeneral).data(from: url)
                guard (response as? HTTPURLResponse)?.statusCode == 200, let unpacked = Gzip.unpack(data) else { throw URLError(.cannotDecodeContentData) }
                try unpacked.write(to: file, options: .atomic)
                database = CountryDatabase(url: file)
                AppModel.shared.log("The list of peer countries is up to date.", .info)
            } catch {
                AppModel.shared.log("The list of peer countries couldn\u{2019}t be downloaded. \(error.localizedDescription)", .warning)
            }
        }
    }
}

enum Gzip {
    /// Foundation reads the compressed part, but not gzip's header around it.
    static func unpack(_ data: Data) -> Data? {
        let bytes = [UInt8](data.prefix(4096))
        guard data.count > 18, bytes[0] == 0x1F, bytes[1] == 0x8B, bytes[2] == 8 else { return nil }
        var offset = 10
        if bytes[3] & 4 != 0 { offset += 2 + Int(bytes[10]) + Int(bytes[11]) << 8 }
        for flag: UInt8 in [8, 16] where bytes[3] & flag != 0 {   // a file name, a comment
            while offset < bytes.count, bytes[offset] != 0 { offset += 1 }
            offset += 1
        }
        if bytes[3] & 2 != 0 { offset += 2 }
        guard offset < data.count - 8 else { return nil }
        return try? (data.dropFirst(offset).dropLast(8) as NSData).decompressed(using: .zlib) as Data
    }
}
