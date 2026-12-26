import AppKit
import UniformTypeIdentifiers

/// What macOS can open with this app, and which app it uses for it now.
enum OpenedItem: CaseIterable, Identifiable {
    case torrentFiles, magnetLinks

    var id: Self { self }

    var label: String {
        switch self {
        case .torrentFiles: "Torrent files"
        case .magnetLinks: "Magnet links"
        }
    }

    /// The app that opens it, nil when there is none.
    var app: URL? {
        switch self {
        case .torrentFiles: NSWorkspace.shared.urlForApplication(toOpen: .torrent)
        case .magnetLinks: URL(string: "magnet:?xt=urn").flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) }
        }
    }

    /// By its ID, because there can be more than one copy of the app.
    var isOurs: Bool { app.flatMap { Bundle(url: $0)?.bundleIdentifier } == Bundle.main.bundleIdentifier }

    static func name(of app: URL) -> String {
        FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")
    }

    /// macOS may ask the person first, and throws when the answer is no.
    func useThisApp() async throws {
        switch self {
        case .torrentFiles: try await NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: .torrent)
        case .magnetLinks: try await NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpenURLsWithScheme: "magnet")
        }
    }
}
