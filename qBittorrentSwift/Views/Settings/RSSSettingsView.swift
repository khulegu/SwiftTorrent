import SwiftUI

struct RSSSettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("rssEnabled") private var isEnabled = true
    @AppStorage("rssRefreshMinutes") private var refreshMinutes = 30
    @AppStorage("rssFetchDelay") private var fetchDelay = 2
    @AppStorage("rssMaxArticles") private var maxArticles = 50
    @AppStorage("rssAutoDownload") private var autoDownload = false
    @AppStorage("rssRepacks") private var repacks = true
    @AppStorage("rssSmartFilters") private var smartFilters = ""
    @State private var showsRules = false
    @State private var importResult: String?

    private static let qBittorrentFolder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/qBittorrent/rss")

    var body: some View {
        Form {
            Section("Reader") {
                Toggle("Fetch RSS feeds", isOn: $isEnabled)
                NumberField("Refresh every", value: $refreshMinutes, in: 1...10_080, unit: "minutes")
                NumberField("Wait between feeds of one site", value: $fetchDelay, in: 0...600, unit: "seconds")
                NumberField("Keep per feed", value: $maxArticles, in: 1...10_000, unit: "articles")
            }
            Section("Automatic Downloads") {
                Toggle("Download what the rules match", isOn: $autoDownload)
                Button("Download Rules…") { showsRules = true }
                Toggle("Also take better copies (REPACK, PROPER)", isOn: $repacks)
            }
            Section {
                LinesEditor(text: $smartFilters).frame(height: 90)
                    .overlay(alignment: .topLeading) {
                        if smartFilters.isEmpty {
                            Text(RSSRule.defaultSmartFilters.joined(separator: "\n")).font(.body.monospaced()).foregroundStyle(.tertiary).padding(.horizontal, 11).padding(.vertical, 6).allowsHitTesting(false)
                        }
                    }
            } header: { Text("How Episodes Are Recognized") } footer: { Text("Regular expressions, one per line. Empty uses the ones shown.") }
            if FileManager.default.fileExists(atPath: Self.qBittorrentFolder.path) {
                Section {
                    HStack {
                        Button("Take Feeds and Rules from qBittorrent") {
                            let (feeds, rules) = model.rss.importFromQBittorrent(Self.qBittorrentFolder)
                            importResult = feeds + rules == 0 ? "Nothing new there." : "\(feeds) feeds and \(rules) rules added."
                        }
                        if let importResult { Text(importResult).foregroundStyle(.secondary) }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showsRules) { RSSRulesSheet(store: model.rss) }
    }
}

#Preview {
    RSSSettingsView()
        .environment(AppModel())
        .frame(width: 700, height: 560)
}
