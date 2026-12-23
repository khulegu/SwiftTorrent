import SwiftUI

/// The qBittorrent servers on other computers that this app controls.
struct ServersSettingsView: View {
    @Environment(Servers.self) private var servers
    @AppStorage("webEnabled") private var webEnabled = false
    @State private var draft: RemoteServer?
    @State private var leaving: RemoteServer?
    private let checks = ServerChecks.shared

    var body: some View {
        SettingsForm {
            SettingsSection("Servers") {
                if servers.list.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "server.rack").font(.system(size: 28)).foregroundStyle(.secondary).padding(.bottom, 2)
                        Text("No Servers").font(.headline)
                        Text("Control qBittorrent on another computer, a NAS or a seedbox from this Mac.")
                            .foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                }
                ForEach(servers.list) { server in
                    ServerRow(server: server, edit: { draft = server }, remove: { leaving = server })
                }
                HStack {
                    if !servers.list.isEmpty { Button("Check All") { servers.list.forEach(checks.check) }.help("Ask every server if it answers") }
                    Spacer()
                    Button("Add Server…") { draft = RemoteServer() }
                }
            } footer: {
                Text("Choose whose torrents the main window shows at the top of its sidebar. The other settings here are about this Mac.")
            }
            SettingsSection("This Mac") {
                LabeledContent {
                    HStack {
                        Text(webEnabled ? "On" : "Off")
                        Button("Web Access…") { SettingsNavigator.shared.open(.web) }
                    }
                } label: {
                    Text("Let other devices control this Mac")
                    Text("From a browser, or an app made for qBittorrent.")
                }
            }
        }
        // Also when the main window changes: the server that was in it has no connection any more.
        .onChange(of: servers.currentServer?.id, initial: true) { _, shown in
            servers.list.filter { $0.id != shown }.forEach(checks.checkIfNeeded)
        }
        .sheet(item: $draft) { ServerSheet(server: $0, showsAfterwards: false).environment(servers) }
        .sheet(item: $leaving) { RemoveServerDialog(server: $0).environment(servers) }
    }
}

private struct ServerRow: View {
    @Environment(Servers.self) private var servers
    @Environment(\.openWindow) private var openWindow
    let server: RemoteServer
    let edit: () -> Void
    let remove: () -> Void
    private let checks = ServerChecks.shared

    private var isShown: Bool { servers.currentServer?.id == server.id }

    /// The server in the main window has a connection of its own.
    private var result: ServerChecks.Result? {
        guard isShown else { return checks.result(server) }
        return switch servers.current.connection {
        case .connecting: .checking
        case .connected: .connected(servers.current.remote?.version ?? "")
        case .failed(let error): .failed(error)
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: server.symbol).font(.title2).foregroundStyle(.secondary).frame(width: 26).help(server.kind?.label ?? "").accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(server.displayName).lineLimit(1).truncationMode(.middle)
                if server.displayName != server.address {
                    Text(server.address).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(server.address)
                }
                status.font(.callout).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            if case .failed(let error) = result, error.needsPerson { Button("Edit…", action: edit) }
            if isShown {
                Text("In the main window").font(.callout).foregroundStyle(.secondary)
            } else {
                Button("Show") { show() }.help("Show its torrents in the main window")
            }
            Menu { choices } label: { Image(systemName: "ellipsis") }
                .menuIndicator(.hidden).fixedSize().accessibilityLabel("More")
        }
        .padding(.vertical, 3)
        .contentShape(.rect)
        .contextMenu { choices }
    }

    @ViewBuilder
    private var status: some View {
        switch result {
        case nil: Text("Not checked")
        case .checking: line("Connecting…", QB.lock)
        case .connected(let version): line(version.isEmpty ? "Connected" : ["Connected, qBittorrent \(version)", server.kind?.place].compactMap(\.self).joined(separator: " "), QB.downloading)
        case .failed(let error): line(error.localizedDescription, QB.error)
        }
    }

    private func line(_ text: String, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var choices: some View {
        Group {
            Button("Show in Main Window", systemImage: "macwindow", action: show)
            Button("Check Connection", systemImage: "arrow.clockwise") { if isShown { servers.current.remote?.reconnect() } else { checks.check(server) } }
            if let url = server.url { Link(destination: url) { Label("Open Web Page", systemImage: "globe") } }
            Divider()
            Button("Edit…", systemImage: "pencil", action: edit)
            Button("Move Up", systemImage: "arrow.up") { servers.move(server, by: -1) }.disabled(server.id == servers.list.first?.id)
            Button("Move Down", systemImage: "arrow.down") { servers.move(server, by: 1) }.disabled(server.id == servers.list.last?.id)
            Divider()
            Button("Remove…", systemImage: "trash", role: .destructive, action: remove)
        }
        .labelStyle(.titleAndIcon)
    }

    private func show() {
        if !isShown { servers.show(server) }
        openWindow(id: qBittorrentSwiftApp.mainWindow)
    }
}

#if DEBUG
#Preview {
    ServersSettingsView()
        .environment(Servers(local: AppModel()))
        .frame(width: 540, height: 480)
}
#endif
