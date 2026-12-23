import SwiftUI

/// This Mac and the servers, with a check at the one on screen. For the sidebar and the menu bar.
struct ServerChoices: View {
    let servers: Servers
    var isMenuBar = false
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
        if isMenuBar {
            Button("Switch Server…", systemImage: "rectangle.2.swap") {
                guard !AppModel.shared.isLocked else { return }
                showWindow()
                servers.isSwitching.toggle()
            }
            .keyboardShortcut("k")
        }
        Button("Add Server…", systemImage: "plus") { servers.add(); showWindow() }
        if !servers.list.isEmpty {
            Button("Manage Servers…", systemImage: "slider.horizontal.3") { SettingsNavigator.shared.open(.servers); NSApp.activate(); openSettings() }
        }
        if let address = current?.url { Link(destination: address) { Label("Open Web Page", systemImage: "globe") } }
    }

    private func show(_ server: RemoteServer?) {
        servers.isSwitching = false
        if servers.currentServer?.id != server?.id { servers.show(server) }
        showWindow()
    }

    /// The window may be closed or in the Dock when the choice comes from the menu bar.
    private func showWindow() { Setup.shared.finish(); openWindow(id: qBittorrentSwiftApp.mainWindow) }

    private func shortcut(_ index: Int) -> KeyboardShortcut? {
        isMenuBar && index < 9 ? KeyboardShortcut(KeyEquivalent(Character("\(index + 1)"))) : nil
    }
}

/// At the top of the sidebar: whose torrents these are.
struct ServerPicker: View {
    @Environment(Servers.self) private var servers
    @Environment(AppModel.self) private var model

    var body: some View {
        Menu {
            ServerChoices(servers: servers)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: model.isRemote ? servers.currentServer?.symbol ?? "server.rack" : "laptopcomputer").foregroundStyle(.secondary).frame(width: 18)
                Text(model.remote?.server.displayName ?? "This Mac").fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                if model.isRemote {
                    Circle().fill(tint).frame(width: 7, height: 7).accessibilityLabel(status)
                }
                Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(.rect)
            .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 7))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help(model.isRemote ? status : "The torrents on this Mac. Click to control a qBittorrent on another computer.")
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
    }

    private var tint: Color {
        switch model.connection {
        case .connected: QB.downloading
        case .connecting: QB.lock
        case .failed: QB.error
        }
    }

    private var status: String {
        switch model.connection {
        case .connected: "Connected, qBittorrent \(model.remote?.version ?? "")"
        case .connecting: "Connecting…"
        case .failed(let error): "Not connected. \(error.localizedDescription)"
        }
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
