import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        TabView {
            BehaviorSettingsView()
                .tabItem { Label("Behavior", systemImage: "switch.2") }
            DownloadsSettingsView()
                .tabItem { Label("Downloads", systemImage: "arrow.down.circle") }
            ConnectionSettingsView()
                .tabItem { Label("Connection", systemImage: "network") }
            SpeedSettingsView()
                .tabItem { Label("Speed", systemImage: "speedometer") }
            BitTorrentSettingsView()
                .tabItem { Label("BitTorrent", systemImage: "dot.radiowaves.left.and.right") }
        }
        .frame(width: 540, height: 440)
        .onReceive(
          NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
        ) { _ in
            model.reloadSettings()
        }
    }
}

#Preview {
    SettingsView()
        .environment(AppModel())
}
