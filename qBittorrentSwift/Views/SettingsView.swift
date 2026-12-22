import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        TabView {
            BehaviorSettingsView().tabItem { Label("Behavior", systemImage: "switch.2") }
            DownloadsSettingsView().tabItem { Label("Downloads", systemImage: "arrow.down.circle") }
            AutomationSettingsView().tabItem { Label("Automation", systemImage: "wand.and.stars") }
            ConnectionSettingsView().tabItem { Label("Connection", systemImage: "network") }
            SpeedSettingsView().tabItem { Label("Speed", systemImage: "speedometer") }
            BitTorrentSettingsView().tabItem { Label("BitTorrent", systemImage: "dot.radiowaves.left.and.right") }
            RSSSettingsView().tabItem { Label("RSS", systemImage: "dot.radiowaves.up.forward") }
            WebSettingsView().tabItem { Label("Web Access", systemImage: "globe") }
            AdvancedSettingsView().tabItem { Label("Advanced", systemImage: "gearshape.2") }
        }
        .frame(width: 700, height: 560)
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).debounce(for: .milliseconds(300), scheduler: DispatchQueue.main)) { _ in
            model.reloadSettings()
        }
        .onDisappear { model.reloadSettings() }
    }
}

#Preview {
    SettingsView()
        .environment(AppModel())
}
