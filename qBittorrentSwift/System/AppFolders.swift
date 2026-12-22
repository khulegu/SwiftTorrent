import Foundation

enum AppFolders {
    /// Sample data must never mix with the real library.
    static let usesSampleData: Bool = {
        let environment = ProcessInfo.processInfo.environment
        return environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" || environment["QBT_MOCK"] == "1"
    }()

    /// Feeds, search plugins, the log and so on.
    static let data: URL = {
        let base = usesSampleData ? FileManager.default.temporaryDirectory.appendingPathComponent("SwiftTorrent sample")
            : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("qBittorrentSwift")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }()

    static func folder(_ name: String) -> URL {
        let url = data.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
