import AppKit

enum AppFolders {
    /// "0.0.1", as in the About window.
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    /// Sample data must never mix with the real library.
    static let usesSampleData: Bool = {
        let environment = ProcessInfo.processInfo.environment
        return environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" || environment["QBT_MOCK"] == "1"
    }()

    /// The torrents, feeds, search plugins, the log and so on.
    static let data: URL = {
        if usesSampleData {
            let base = FileManager.default.temporaryDirectory.appendingPathComponent("SwiftTorrent sample")
            try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            return base
        }
        return library(in: .applicationSupportDirectory)
    }()

    /// Whether the app was used before on this Mac. Ask before `data`, which makes the folder.
    static var hasData: Bool { names.contains { FileManager.default.fileExists(atPath: URL.applicationSupportDirectory.appending(path: $0).path) } }

    /// The name of the folder now, and the one from before the app was called SwiftTorrent.
    private static let names = ["SwiftTorrent", "qBittorrentSwift"]

    /// Gives an old folder its new name. When that isn't possible, the old one stays in use: a new and
    /// empty one would look as if all torrents were gone. Also while another copy of the app is open:
    /// that one still writes to the old folder.
    static func library(in support: URL) -> URL {
        let files = FileManager.default, folder = support.appending(path: names[0], directoryHint: .isDirectory), old = support.appending(path: names[1], directoryHint: .isDirectory)
        if !files.fileExists(atPath: folder.path), files.fileExists(atPath: old.path) {
            guard !anotherCopyRuns else { return old }
            do { try files.moveItem(at: old, to: folder) } catch { return old }
        }
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static var anotherCopyRuns: Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").contains { $0.processIdentifier != getpid() && !$0.isTerminated }
    }

    static func folder(_ name: String) -> URL {
        let url = data.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
