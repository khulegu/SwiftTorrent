import SwiftUI

/// The pages of the settings window, in the order of its sidebar.
enum SettingsPage: String, CaseIterable, Identifiable {
    case app, general, servers, interface, downloads, categories, automation, rss, connection, speed, bitTorrent, web, experimental, advanced

    var id: Self { self }

    /// The app itself has a row of its own above these.
    static let groups: [[SettingsPage]] = [
        [.general, .interface, .servers],
        [.downloads, .categories, .automation, .rss],
        [.connection, .speed, .bitTorrent, .web],
        [.experimental, .advanced]
    ]

    var title: String {
        switch self {
        case .app: "SwiftTorrent"
        case .general: "General"
        case .servers: "Remote Servers"
        case .interface: "Interface"
        case .downloads: "Downloads"
        case .categories: "Categories & Tags"
        case .automation: "Automation"
        case .rss: "RSS"
        case .connection: "Connection"
        case .speed: "Speed"
        case .bitTorrent: "BitTorrent"
        case .web: "Web Access"
        case .experimental: "Experimental"
        case .advanced: "Advanced"
        }
    }

    var symbol: String {
        switch self {
        case .app: "cloud.fill"
        case .general: "gearshape.fill"
        case .servers: "server.rack"
        case .interface: "macwindow"
        case .downloads: "arrow.down"
        case .categories: "folder.fill"
        case .automation: "wand.and.stars"
        case .rss: "dot.radiowaves.up.forward"
        case .connection: "network"
        case .speed: "gauge.with.dots.needle.67percent"
        case .bitTorrent: "point.3.connected.trianglepath.dotted"
        case .web: "globe"
        case .experimental: "flask.fill"
        case .advanced: "slider.horizontal.3"
        }
    }

    /// Behind the white symbol, so none of them is light.
    var color: Color {
        switch self {
        case .app, .downloads: Color(hex: 0x1E7CF2)
        case .general: Color(hex: 0x85858C)
        case .servers: Color(hex: 0x9A4FE0)
        case .interface: Color(hex: 0xE0457B)
        case .categories: Color(hex: 0xBF8410)
        case .automation: Color(hex: 0x5B5BD6)
        case .rss: Color(hex: 0xF08019)
        case .connection: Color(hex: 0x2AA84A)
        case .speed: Color(hex: 0xE5484D)
        case .bitTorrent: Color(hex: 0x12909E)
        case .web: Color(hex: 0x2F6FE4)
        case .experimental: Color(hex: 0x8A6A3F)
        case .advanced: Color(hex: 0x5C6470)
        }
    }

    /// What the search finds: the settings of every section, under the section's title. A new
    /// setting has to be added here too.
    @MainActor var sections: [(title: String, settings: [String])] {
        switch self {
        case .app: [
            ("Session", ["Transfers", "Incoming connections"]),
            ("Updates", Updates.shared.isAvailable ? ["Check for updates automatically", "Install updates when SwiftTorrent quits"] : [])
        ]
        case .general: [
            ("Default App", ["Torrent files", "Magnet links"]),
            ("Removing Torrents", ["Confirm when removing torrents", "Tick \u{201C}Also move the files to the Trash\u{201D} at first"]),
            ("Action on Double-Click", ["Downloading torrents", "Completed torrents"]),
            ("macOS", ["Notify me when a download finishes", "Keep the Mac awake while downloading", "Keep the Mac awake while seeding"]),
            ("Spotlight", ["Show my torrents in Spotlight"]),
            ("Lock", ["Password"])
        ]
        case .servers: [("Servers", ["Add Server…"]), ("This Mac", ["Let other devices control this Mac"])]
        case .interface: [
            ("Appearance", ["Appearance"]),
            ("Transfer List", ["Table", "Status icons", "Animate the icons for metadata, checking and moving", "Use alternating row colors", "Color the status by torrent state"]),
            ("Sidebar", ["Show Search", "Show RSS"]),
            ("Menu Bar", ["Show in the menu bar"]),
            ("Dock", ["Show speeds on the Dock icon"])
        ]
        case .downloads: [
            ("When Adding a Torrent", ["Show the Add Torrent dialog", "Content layout", "Don\u{2019}t start it automatically", "Stop when", "Add to the top of the queue",
                                       "If it is already in the list", "Move the torrent file to the Trash afterwards"]),
            ("Files", ["Reserve disk space for all files", "Add .!qB to the names of incomplete files", "Leave out files with these names"]),
            ("Folders", ["Save to", "Keep incomplete torrents in another folder", "Copy torrent files to a folder", "Copy torrent files of finished downloads"])
        ]
        case .categories: [
            ("Categories", ["Add Category…"]),
            ("Tags", ["Add Tag…"]),
            ("New Torrents", ["Category for new torrents"]),
            ("Automatic Management", ["Categories decide where new torrents go", "Move them when their category changes", "Move them when a folder changes", "Use subcategories"])
        ]
        case .automation: [
            ("Watched Folders", ["Watch a Folder…"]),
            ("Run a Program", ["When a torrent is added", "When a download finishes"]),
            ("Email When a Download Finishes", ["Send an email"])
        ]
        case .rss: [
            ("Reader", ["Fetch RSS feeds", "Refresh every", "Wait between feeds of one site", "Keep per feed"]),
            ("Automatic Downloads", ["Download what the rules match", "Download Rules…", "Also take better copies (REPACK, PROPER)"]),
            ("How Episodes Are Recognized", [])
        ]
        case .connection: [
            ("Listening Port", ["Choose a new port at every launch", "Port for incoming connections", "Open the port on my router (UPnP / NAT-PMP)", "Talk to peers with"]),
            ("Limits", ["Connections", "Connections per torrent", "Upload slots", "Upload slots per torrent"]),
            ("Network", ["Connection", "Address"]),
            ("Proxy", ["Type"]),
            ("I2P", ["Use I2P"]),
            ("Blocked Addresses", ["Use a list (.dat, .p2p, .p2b)", "Apply it to trackers too", "Banned by hand"])
        ]
        case .speed: [
            ("Speed Limits", ["Download", "Upload"]),
            ("Alternative Speed Limits", ["Download", "Upload", "Use them at set times"]),
            ("Limits Apply To", ["Transport overhead (estimated TCP/IP)", "\u{00B5}TP connections", "Peers on the local network"])
        ]
        case .bitTorrent: [
            ("Peer Discovery", ["Enable DHT (decentralized network)", "Enable Peer Exchange (PeX)", "Enable Local Peer Discovery"]),
            ("Stop Seeding", ["When the ratio reaches", "After seeding for some time", "After some time without a transfer", "Then"]),
            ("Torrent Queueing", ["Enable queueing"]),
            ("Trackers for New Downloads", ["Add these trackers", "Add trackers from a list on the web"]),
            ("Privacy", ["Encryption mode", "Enable anonymous mode"])
        ]
        case .web: [
            ("Browser", ["Control SwiftTorrent from a browser"]),
            ("Security", UserDefaults.standard.bool(forKey: "webEnabled") ? ["Use HTTPS", "No password from this Mac itself", "Ban after", "Ban for", "Sign out after", "Allowed names", "API key"] : []),
            ("Dynamic DNS", ["Keep a name pointed at this Mac"]),
            ("Built-in Tracker", ["Run a tracker on this Mac"])
        ]
        case .experimental: [("Posters", ["Show posters and covers"])]
        case .advanced:
            [("Files and Tools", ["Check files again when a download finishes", "Show the countries of peers", "Python for search", "Keep a log file", "Cookies…"])]
                + AdvancedSetting.groups.map { ($0.title, $0.settings.map(\.label)) }
        }
    }

    /// The settings with this text in their name, or in the title of their section.
    @MainActor func hits(for query: String) -> [SettingsHit] {
        sections.flatMap { section in
            let isSection = section.title.localizedStandardContains(query)
            let settings = section.settings.filter { isSection || $0.localizedStandardContains(query) }
            if settings.isEmpty, isSection, section.title != "Updates", section.title != "Security" { return [SettingsHit(page: self, section: section.title, setting: section.title, label: section.title)] }
            return settings.map {
                // "Type" alone says nothing when it was found because of "Proxy".
                SettingsHit(page: self, section: section.title, setting: $0, label: $0.localizedStandardContains(query) ? $0 : "\(section.title): \($0)")
            }
        }
    }
}

/// One setting that the search found.
struct SettingsHit: Hashable {
    let page: SettingsPage
    let section: String
    let setting: String
    /// As it is in the results.
    let label: String
}

/// Which page the settings window shows, and the ones before it.
@MainActor @Observable
final class SettingsNavigator {
    static let shared = SettingsNavigator()

    private(set) var page = SettingsPage.general
    /// The section to scroll to. `jump` changes every time, also for the same section.
    private(set) var section: String?
    private(set) var jump = 0
    private var back: [SettingsPage] = []
    private var forward: [SettingsPage] = []

    var canGoBack: Bool { !back.isEmpty }
    var canGoForward: Bool { !forward.isEmpty }

    func open(_ page: SettingsPage, section: String? = nil) {
        if page != self.page {
            back.append(self.page)
            forward = []
            self.page = page
        }
        self.section = section
        jump += 1
    }

    func goBack() {
        guard let last = back.popLast() else { return }
        forward.append(page)
        section = nil
        page = last
    }

    func goForward() {
        guard let next = forward.popLast() else { return }
        back.append(page)
        section = nil
        page = next
    }
}
