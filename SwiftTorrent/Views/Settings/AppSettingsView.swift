import SwiftUI

/// The first page: the app, and whether it is at work.
struct AppSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        SettingsForm {
            Section {
                HStack(spacing: 14) {
                    Image(nsImage: NSImage(named: NSImage.applicationIconName) ?? NSImage()).resizable().frame(width: 64, height: 64).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("SwiftTorrent").font(.title2.weight(.semibold))
                        Text("Version \(AppFolders.version)").foregroundStyle(.secondary)
                    }
                    Spacer()
                    if Updates.shared.isAvailable {
                        Button("Check for Updates…") { Updates.shared.check() }.disabled(!Updates.shared.canCheck)
                    }
                }
            }
            SettingsSection("Session") {
                LabeledContent {
                    HStack {
                        Text(model.isSessionPaused ? "Paused" : "Running")
                        Button(model.isSessionPaused ? "Continue" : "Pause") { model.isSessionPaused.toggle() }
                    }
                } label: {
                    Text("Transfers")
                    Text("Pausing stops everything on this Mac without changing the torrents.")
                }
                LabeledContent {
                    Button("Connection…") { SettingsNavigator.shared.open(.connection, section: "Listening Port") }
                } label: {
                    Text("Incoming connections")
                    HStack(spacing: 5) {
                        Circle().fill(connection.color).frame(width: 7, height: 7).accessibilityHidden(true)
                        Text(connection.text)
                    }
                }
            }
            if Updates.shared.isAvailable { UpdateSettingsSection(updates: Updates.shared) }
        }
    }

    private var connection: (text: String, color: Color) {
        switch model.stats.connection {
        case .online: ("Other people can reach this Mac.", QB.downloading)
        case .firewalled: ("None yet. A firewall or router may be blocking the port.", QB.lock)
        case .offline: ("Not connected.", QB.error)
        }
    }
}

#Preview {
    AppSettingsView()
        .environment(AppModel())
        .frame(width: 540, height: 440)
}
