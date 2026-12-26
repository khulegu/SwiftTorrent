import AppKit
import Foundation

@MainActor
enum NSApplicationShutdown { static func quit() { NSApp.terminate(nil) } }

/// A small tracker of one's own, for sharing between a few people without anyone else's.
actor EmbeddedTracker {
    private struct Peer { var id: Data; var address: [UInt8]; var port: UInt16; var isSeed: Bool; var seen: Date }
    private var swarms: [Data: [Data: Peer]] = [:]
    private static let interval = 1800, maxSwarms = 2000, maxPeers = 500

    @MainActor private static var server: HTTPServer?
    @MainActor private static var applied: [String] = []

    @MainActor
    static func reload() {
        let port = TorrentSettings.number("trackerPort", 9000)
        let wanted = [String(TorrentSettings.flag("trackerEnabled", false)), String(port)]
        guard wanted != applied else { return }
        applied = wanted
        server?.stop()
        server = nil
        guard wanted[0] == "true" else { return }
        let tracker = EmbeddedTracker()
        do {
            server = try HTTPServer(address: "", port: port, bodyLimit: { _ in 0 }) { await tracker.answer($0) }
            server?.start { error in
                Task { @MainActor in AppModel.shared.log(error.map { "The built-in tracker couldn\u{2019}t start. \($0)" } ?? "The built-in tracker runs at port \(port).", error == nil ? .info : .warning) }
            }
        } catch {
            AppModel.shared.log("The built-in tracker couldn\u{2019}t start. \(error.localizedDescription)", .warning)
        }
    }

    private func answer(_ request: HTTPRequest) -> HTTPResponse {
        guard request.path == "/announce" else { return .text("Not Found", status: 404) }
        let fields = Self.rawFields(request.query)
        func text(_ name: String) -> String { String(decoding: fields[name] ?? Data(), as: UTF8.self) }
        guard let hash = fields["info_hash"], hash.count == 20, let id = fields["peer_id"], id.count == 20,
              let port = UInt16(text("port")), port > 0, let address = Self.bytes(request.remoteAddress) else { return Self.failure("Invalid request") }

        let limit = Date.now.addingTimeInterval(-TimeInterval(Self.interval) * 2)
        swarms = swarms.compactMapValues { peers in
            let alive = peers.filter { $0.value.seen > limit }
            return alive.isEmpty ? nil : alive
        }
        var swarm = swarms[hash] ?? [:]
        let key = Data(address) + withUnsafeBytes(of: port.bigEndian) { Data($0) }
        if text("event") == "stopped" {
            swarm[key] = nil
        } else {
            guard swarm[key] != nil || swarm.count < Self.maxPeers, swarms[hash] != nil || swarms.count < Self.maxSwarms else { return Self.failure("Tracker is full") }
            swarm[key] = Peer(id: id, address: address, port: port, isSeed: text("left") == "0", seen: .now)
        }
        swarms[hash] = swarm.isEmpty ? nil : swarm

        let wanted = min(max(Int(text("numwant")) ?? 50, 0), 200)
        // A client that announces from several network addresses must not be told about itself.
        let others = swarm.filter { $0.key != key && $0.value.id != id }.shuffled().prefix(wanted)
        let v4 = others.filter { $0.value.address.count == 4 }.reduce(Data()) { $0 + $1.key }
        let v6 = others.filter { $0.value.address.count == 16 }.reduce(Data()) { $0 + $1.key }
        let seeds = swarm.values.count(where: \.isSeed)
        var body = Data("d8:completei\(seeds)e10:incompletei\(swarm.count - seeds)e8:intervali\(Self.interval)e5:peers\(v4.count):".utf8)
        body += v4 + Data("6:peers6\(v6.count):".utf8) + v6 + Data("e".utf8)
        return HTTPResponse(body: body)
    }

    private static func failure(_ reason: String) -> HTTPResponse { .text("d14:failure reason\(reason.utf8.count):\(reason)e") }

    /// Hashes are bytes, not text, so the usual decoding would spoil them.
    private static func rawFields(_ query: String) -> [String: Data] {
        var result: [String: Data] = [:]
        for pair in query.split(separator: "&") {
            let sides = pair.split(separator: "=", maxSplits: 1)
            guard sides.count == 2 else { continue }
            var data = Data(), bytes = Array(sides[1].utf8)[...]
            while let byte = bytes.popFirst() {
                if byte == UInt8(ascii: "%"), bytes.count >= 2, let value = UInt8(String(decoding: bytes.prefix(2), as: UTF8.self), radix: 16) {
                    data.append(value)
                    bytes = bytes.dropFirst(2)
                } else {
                    data.append(byte)
                }
            }
            result[String(sides[0])] = data
        }
        return result
    }

    private static func bytes(_ address: String) -> [UInt8]? {
        var v4 = in_addr(), v6 = in6_addr()
        if inet_pton(AF_INET, address, &v4) == 1 { return withUnsafeBytes(of: &v4) { Array($0) } }
        if inet_pton(AF_INET6, address, &v6) == 1 { return withUnsafeBytes(of: &v6) { Array($0) } }
        return nil
    }
}
