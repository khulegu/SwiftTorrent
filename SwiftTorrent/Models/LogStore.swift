import Foundation
import Observation

/// The execution log: in memory for its window, and in a file for later.
@MainActor
@Observable
final class LogStore {
    private(set) var entries: [LogEntry] = []
    /// Addresses the IP filter turned away. There can be many, so they have a list of their own.
    private(set) var blockedPeers: [LogEntry] = []

    @ObservationIgnored private var nextID = 0
    @ObservationIgnored let file = AppFolders.folder("logs").appendingPathComponent("SwiftTorrent.log")
    private static let limit = 10_000

    func add(_ message: String, _ level: LogEntry.Level = .normal, date: Date = .now) {
        entries.append(LogEntry(id: nextID, date: date, level: level, message: message))
        nextID += 1
        if entries.count > Self.limit { entries.removeFirst(Self.limit / 10) }
        write(entries.last!)
    }

    func addBlockedPeer(_ address: String, date: Date) {
        blockedPeers.append(LogEntry(id: nextID, date: date, level: .info, message: address))
        nextID += 1
        if blockedPeers.count > Self.limit { blockedPeers.removeFirst(Self.limit / 10) }
    }

    func clear() {
        entries = []
        blockedPeers = []
    }

    private func write(_ entry: LogEntry) {
        guard TorrentSettings.flag("logFileEnabled", true) else { return }
        let line = Data("(\(entry.level.label)) \(entry.date.formatted(.iso8601)) - \(entry.message)\n".utf8)
        let manager = FileManager.default
        let size = (try? manager.attributesOfItem(atPath: file.path))?[.size] as? Int ?? 0
        if size > TorrentSettings.number("logFileKiB", 1024) * 1024 {
            // One older file is kept.
            let old = file.appendingPathExtension("old")
            try? manager.removeItem(at: old)
            try? manager.moveItem(at: file, to: old)
        }
        if let handle = try? FileHandle(forWritingTo: file) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        } else {
            try? line.write(to: file)
        }
    }
}
