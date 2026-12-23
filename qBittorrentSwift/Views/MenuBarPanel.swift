import SwiftUI

/// What opens from the menu bar: the transfers of this Mac, or of the server the window shows, and
/// the commands you want without the window.
struct MenuBarPanel: View {
    @Bindable var model: AppModel
    let servers: Servers
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    private static let rowLimit = 6

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The names of the torrents are what the lock hides.
            if AppModel.shared.isLocked {
                Label("SwiftTorrent is locked", systemImage: "lock.fill")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(24)
            } else {
                if !servers.list.isEmpty { computer.padding(.horizontal, 12).padding(.top, 10) }
                header.padding(12)
                Divider()
                transfers.padding(.vertical, 6)
                Divider()
                HStack(spacing: 8) {
                    Button("Add Link…", systemImage: "link") { show { model.addLink() } }
                    Button("Open File…", systemImage: "doc.badge.plus") { show { model.chooseTorrentFiles() } }
                }
                .padding(12)
            }
            Divider()
            footer.padding(.horizontal, 12).padding(.vertical, 8)
        }
        .frame(width: 320)
    }

    private var computer: some View {
        Picker("Computer", selection: Binding(get: { servers.currentServer?.id }, set: { id in servers.show(servers.list.first { $0.id == id }) })) {
            Label("This Mac", systemImage: "laptopcomputer").tag(UUID?.none)
            ForEach(servers.list) { Label($0.displayName, systemImage: "server.rack").tag(UUID?.some($0.id)) }
        }
        .labelsHidden()
    }

    private var header: some View {
        HStack(spacing: 12) {
            speed("arrow.down", model.globalDownSpeed, QB.downloading, "Download speed")
            speed("arrow.up", model.globalUpSpeed, QB.seeding, "Upload speed")
            Spacer(minLength: 0)
            Toggle("Alternative Speed Limits", systemImage: "tortoise", isOn: $model.alternativeSpeedLimits)
                .toggleStyle(.button)
                .help("Alternative Speed Limits")
            // A server has no command for this.
            if !model.isRemote {
                Toggle("Pause Session", systemImage: "pause.fill", isOn: $model.isSessionPaused)
                    .toggleStyle(.button)
                    .help(model.isSessionPaused ? "Go on with all transfers" : "Pause all transfers")
            }
        }
        .labelStyle(.iconOnly)
    }

    private func speed(_ symbol: String, _ value: Int64, _ tint: Color, _ name: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.caption.bold()).foregroundStyle(tint)
            Text(Format.speed(value)).monospacedDigit().lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(Format.speed(value))
    }

    @ViewBuilder private var transfers: some View {
        let list = shown
        if list.isEmpty {
            Text(empty)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
        } else {
            ForEach(list.prefix(Self.rowLimit)) { torrent in
                MenuBarRow(torrent: torrent, start: { model.start([torrent.id]) }, stop: { model.stop([torrent.id]) }) {
                    show {
                        model.sidebar.showAll()
                        model.selection = [torrent.id]
                    }
                }
            }
            if list.count > Self.rowLimit {
                Button("\(list.count - Self.rowLimit) more…") { show {} }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
            }
        }
    }

    private var empty: String {
        if model.isRemote, model.connection != .connected {
            if case .failed(let error) = model.connection { return error.localizedDescription }
            return "Connecting…"
        }
        return model.torrents.isEmpty ? "No torrents yet" : "Nothing is moving right now"
    }

    /// Downloads first, the fastest on top, then stopped ones, then what is being sent.
    private var shown: [Torrent] {
        func rank(_ torrent: Torrent) -> Int? {
            if torrent.state.isDownloading { return 0 }
            if torrent.state == .pausedDownload || torrent.state == .error { return 1 }
            return torrent.uploadSpeed > 0 ? 2 : nil
        }
        return model.torrents.compactMap { torrent in rank(torrent).map { (torrent, $0) } }
            .sorted { ($0.1, -$0.0.downloadSpeed, -$0.0.uploadSpeed, $0.0.name) < ($1.1, -$1.0.downloadSpeed, -$1.0.uploadSpeed, $1.0.name) }
            .map(\.0)
    }

    private var footer: some View {
        HStack(spacing: 14) {
            Button("Show SwiftTorrent") { show {} }
            Spacer()
            Button("Settings", systemImage: "gearshape") { NSApp.activate(); openSettings() }.help("Settings")
            Button("Quit SwiftTorrent", systemImage: "power") { NSApp.terminate(nil) }.help("Quit SwiftTorrent")
        }
        .buttonStyle(.borderless)
        .labelStyle(.iconOnly)
    }

    private func show(_ action: () -> Void) {
        Setup.shared.finish(); openWindow(id: qBittorrentSwiftApp.mainWindow)
        NSApp.activate()
        if !AppModel.shared.isLocked { action() }
    }
}

private struct MenuBarRow: View {
    let torrent: Torrent
    let start: () -> Void
    let stop: () -> Void
    let show: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: show) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(torrent.name).lineLimit(1).truncationMode(.middle)
                    HStack(spacing: 8) {
                        CustomProgressBar(value: torrent.progress, fill: torrent.state.progressTint)
                        Text(detail).font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                            .frame(width: 112, alignment: .trailing)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Show “\(torrent.name)” in the window")

            Button(torrent.state.isPaused ? "Start" : "Stop", systemImage: torrent.state.isPaused ? "play.fill" : "stop.fill",
                   action: torrent.state.isPaused ? start : stop)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .frame(width: 16)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
    }

    private var detail: String {
        if torrent.downloadSpeed > 0 {
            return Format.speed(torrent.downloadSpeed) + (torrent.eta == nil ? "" : ", " + Format.eta(torrent.eta))
        }
        return torrent.uploadSpeed > 0 ? "↑ " + Format.speed(torrent.uploadSpeed) : torrent.statusLabel
    }
}

#Preview("Menu bar") {
    let model = AppModel()
    MenuBarPanel(model: model, servers: Servers(local: model))
}
