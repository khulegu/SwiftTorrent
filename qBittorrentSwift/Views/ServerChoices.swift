import SwiftUI

/// This Mac and the servers, with a check at the one on screen: the Server menu in the menu bar.
struct ServerChoices: View {
    let servers: Servers
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let current = servers.currentServer
        Toggle(isOn: Binding(get: { current == nil }, set: { _ in show(nil) })) { Label("This Mac", systemImage: "laptopcomputer") }
            .keyboardShortcut(shortcut(0))
        ForEach(Array(servers.list.enumerated()), id: \.element.id) { index, server in
            Toggle(isOn: Binding(get: { current?.id == server.id }, set: { _ in show(server) })) {
                Label(server.displayName, systemImage: server.symbol)
            }
            .keyboardShortcut(shortcut(index + 1))
        }
        Divider()
        Button("Switch Server…", systemImage: "rectangle.2.swap") {
            guard !AppModel.shared.isLocked else { return }
            showWindow()
            servers.isSwitching = true
        }
        .keyboardShortcut("k")
        Button("Add Server…", systemImage: "plus") { servers.add(); showWindow() }
        if !servers.list.isEmpty {
            Button("Manage Servers…", systemImage: "slider.horizontal.3") { SettingsNavigator.shared.open(.servers); NSApp.activate(); openSettings() }
        }
        if let address = current?.url { Link(destination: address) { Label("Open Web Page", systemImage: "globe") } }
    }

    private func show(_ server: RemoteServer?) {
        if servers.currentServer?.id != server?.id { servers.show(server) }
        showWindow()
    }

    /// The window may be closed or in the Dock when the choice comes from the menu bar.
    private func showWindow() { Setup.shared.finish(); openWindow(id: qBittorrentSwiftApp.mainWindow) }

    private func shortcut(_ index: Int) -> KeyboardShortcut? {
        index < 9 ? KeyboardShortcut(KeyEquivalent(Character("\(index + 1)"))) : nil
    }
}

/// Above the list, when the torrents in it may be out of date.
struct ConnectionBanner: View {
    @Environment(Servers.self) private var servers
    @Environment(AppModel.self) private var model

    var body: some View {
        if case .failed(let error) = model.connection, !model.torrents.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "wifi.exclamationmark").foregroundStyle(QB.error)
                Text("Not connected, so this may be out of date. \(error.localizedDescription)").lineLimit(2)
                Spacer()
                ConnectionButtons(error: error)
            }
            .font(.callout)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.bar)
            .overlay(alignment: .bottom) { Divider() }
        }
    }
}

struct ConnectionButtons: View {
    @Environment(Servers.self) private var servers
    @Environment(AppModel.self) private var model
    let error: RemoteError

    var body: some View {
        Button("Try Again") { model.remote?.reconnect() }
        Button("Edit Server…") { servers.draft = servers.currentServer }
    }
}
