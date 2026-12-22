import SwiftUI

/// Shows which app opens torrent files and magnet links, and makes it this one.
struct DefaultAppSection: View {
    @State private var apps: [OpenedItem: URL] = [:]
    /// What still opens with another app after the button.
    @State private var refused: [OpenedItem] = []
    @State private var isChanging = false

    private var others: [OpenedItem] { OpenedItem.allCases.filter { !isOurs($0) } }

    var body: some View {
        Section {
            ForEach(OpenedItem.allCases) { item in
                LabeledContent(item.label) {
                    HStack(spacing: 5) {
                        if let app = apps[item] {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 16, height: 16).accessibilityHidden(true)
                        }
                        Text(apps[item].map(name) ?? "No app")
                    }
                }
            }
            if !others.isEmpty {
                LabeledContent {
                    Button("Use SwiftTorrent", action: change).disabled(isChanging)
                } label: {
                    if !refused.isEmpty {
                        Text("macOS didn't change \(refused.map { $0.label.lowercased() }.formatted(.list(type: .and))).").foregroundStyle(.secondary)
                    }
                }
            }
        } header: { Text("Default App") } footer: {
            Text("The app that opens when you double-click a torrent file or click a magnet link.")
        }
        .onAppear(perform: read)
        // It can also change in Finder, or in the other app.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in read() }
    }

    private func read() {
        apps = Dictionary(uniqueKeysWithValues: OpenedItem.allCases.compactMap { item in item.app.map { (item, $0) } })
        refused.removeAll(where: isOurs)
    }

    private func change() {
        isChanging = true
        Task {
            // One after the other, because macOS may ask about each.
            let wanted = others
            for item in wanted { try? await item.useThisApp() }
            read()
            refused = wanted.filter { !isOurs($0) }
            isChanging = false
        }
    }

    /// By its ID, because there can be more than one copy of the app.
    private func isOurs(_ item: OpenedItem) -> Bool {
        apps[item].flatMap { Bundle(url: $0)?.bundleIdentifier } == Bundle.main.bundleIdentifier
    }

    private func name(_ app: URL) -> String {
        FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")
    }
}

#Preview {
    Form { DefaultAppSection() }.formStyle(.grouped).frame(width: 540, height: 240)
}
