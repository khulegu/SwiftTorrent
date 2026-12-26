import SwiftUI

/// qBittorrent's status bar: disk space, DHT, connection, the turtle, and the two speeds.
struct StatusBarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 12) {
            if let space = model.freeDiskSpace {
                Label("\(Format.size(space)) free", systemImage: "internaldrive")
                    .help("Free space on the disk downloads are saved to")
            }
            Spacer()
            Text("DHT: \(model.dhtNodes) nodes")
            ConnectionIcon(connection: model.stats.connection)
            Divider().frame(height: 12)
            TurtleButton(model: model)
            SpeedMenu(direction: .download, speed: model.globalDownSpeed, total: model.globalDownSession,
                      isAlternative: model.alternativeSpeedLimits)
            SpeedMenu(direction: .upload, speed: model.globalUpSpeed, total: model.globalUpSession,
                      isAlternative: model.alternativeSpeedLimits)
            if !model.showsDetails, model.sidebar.page == nil { ShowDetailsButton(model: model) }
        }
        .foregroundStyle(.secondary)
        .font(.callout)
        .monospacedDigit()
        .padding(.horizontal, 12)
        .frame(height: 28)
        .background(.regularMaterial)
        .background(ListCover())
        .overlay(alignment: .top) { Divider() }
    }
}

/// The way back for details that were hidden with their button or dragged shut.
private struct ShowDetailsButton: View {
    let model: AppModel

    var body: some View {
        let hasTorrent = !model.selectionSummary.isEmpty
        Button("Show Details", systemImage: "rectangle.bottomthird.inset.filled") { model.showsDetails = true }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .disabled(!hasTorrent)
            .help(hasTorrent ? "Show the details (⌥⌘I)" : "Select a torrent to see its details")
    }
}

private struct ConnectionIcon: View {
    let connection: SessionStats.Connection

    var body: some View {
        Image(systemName: symbol)
            .foregroundStyle(tint)
            .help(explanation)
            .accessibilityLabel(explanation)
    }

    private var symbol: String {
        switch connection {
        case .online, .firewalled: "globe"
        case .offline: "network.slash"
        }
    }

    private var tint: Color {
        switch connection {
        case .online: QB.downloading
        case .firewalled: QB.lock
        case .offline: QB.error
        }
    }

    private var explanation: String {
        switch connection {
        case .online: "Connected"
        case .firewalled: "No incoming connections yet. A firewall or router may be blocking the port."
        case .offline: "Not connected"
        }
    }
}

private struct TurtleButton: View {
    @Bindable var model: AppModel

    var body: some View {
        Toggle(isOn: $model.alternativeSpeedLimits) {
            Label("Alternative Speed Limits", systemImage: model.alternativeSpeedLimits ? "tortoise.fill" : "tortoise")
                .labelStyle(.iconOnly)
                .foregroundStyle(model.alternativeSpeedLimits ? AnyShapeStyle(QB.lock) : AnyShapeStyle(.secondary))
        }
        .toggleStyle(.button)
        .buttonStyle(.plain)
        .help(help)
    }

    private var help: String {
        guard model.alternativeSpeedLimits else { return "Alternative speed limits are off" }
        return "Alternative speed limits are on" + ((model.isRemote ? nil : model.slowUntil).map { " until \($0.formatted(date: .omitted, time: .shortened))" } ?? "")
    }
}

/// A speed that opens the limits for its direction, like clicking it in qBittorrent.
private struct SpeedMenu: View {
    enum Direction { case download, upload }

    let direction: Direction
    let speed: Int64
    let total: Int64
    let isAlternative: Bool

    // The same keys as the Speed settings; reloadSettings applies them.
    @AppStorage("globalDownloadKiB") private var globalDownload = 0
    @AppStorage("globalUploadKiB") private var globalUpload = 0
    @AppStorage("altDownloadKiB") private var altDownload = 50
    @AppStorage("altUploadKiB") private var altUpload = 10
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    private static let choices = [0, 100, 250, 500, 1024, 2048, 5120, 10240]

    var body: some View {
        Menu {
            Picker(isAlternative ? "Alternative Limit" : "Speed Limit", selection: limit) {
                ForEach(options, id: \.self) { kiB in
                    Text(kiB == 0 ? "Unlimited" : Format.speed(Int64(kiB) * 1024)).tag(kiB)
                }
            }
            .pickerStyle(.inline)
            if !model.isRemote {
                Divider()
                Button("Speed Settings…") { SettingsNavigator.shared.open(.speed); openSettings() }
            }
        } label: {
            Text("\(Text(Image(systemName: direction == .download ? "arrow.down" : "arrow.up")).foregroundStyle(tint)) \(Format.speed(speed)) (\(Format.size(total)))")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(limit.wrappedValue == 0 ? "No limit. Click to set one." : "Limited to \(Format.speed(Int64(limit.wrappedValue) * 1024)). Click to change.")
    }

    private var tint: Color { direction == .download ? QB.downloading : QB.seeding }

    /// The usual limits, plus the current one if it was typed in Settings.
    private var options: [Int] { Set(Self.choices + [limit.wrappedValue]).sorted() }

    private var limit: Binding<Int> {
        if let remote = model.remote {
            let now = direction == .download ? model.stats.downloadLimit : model.stats.uploadLimit
            return Binding(get: { Int(now / 1024) }, set: { remote.setSpeedLimit(download: direction == .download, bytesPerSecond: Int64($0) * 1024) })
        }
        let stored = switch (direction, isAlternative) {
        case (.download, false): $globalDownload
        case (.upload, false): $globalUpload
        case (.download, true): $altDownload
        case (.upload, true): $altUpload
        }
        return Binding(get: { stored.wrappedValue }, set: { stored.wrappedValue = $0; model.reloadSettings() })
    }
}

#Preview {
    StatusBarView()
        .environment(AppModel())
        .frame(width: 900)
}
