import SwiftUI

struct SetupBackdrop: View {
    var body: some View {
        LinearGradient(colors: [Color(light: 0xDCEBFD, dark: 0x1D304D), Color(light: 0xEEE7FC, dark: 0x30274B)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Shows what the answer on the page does.
struct SetupPicture: View {
    let page: Setup.Page

    var body: some View {
        switch page {
        case .hello: HelloPicture()
        case .folder: FolderPicture()
        case .links: LinksPicture()
        case .move: MovePicture()
        case .notifications: NotificationPicture()
        case .share: SharePicture()
        case .look: LookPicture()
        case .table: TablePicture()
        case .menuBar: MenuBarPicture()
        case .ready: ReadyPicture()
        }
    }
}

private struct AppIcon: View {
    let size: CGFloat
    var body: some View { Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: size, height: size) }
}

/// A white card, as on a desk.
private extension View {
    func setupCard(_ radius: CGFloat = 10) -> some View {
        background(Color(light: 0xFFFFFF, dark: 0x3A3A42), in: .rect(cornerRadius: radius)).shadow(color: .black.opacity(0.14), radius: 8, y: 4)
    }
}

/// Small pieces fly to the cloud, as in a download.
private struct HelloPicture: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if reduceMotion {
                pieces(at: nil)
            } else {
                TimelineView(.animation) { pieces(at: $0.date.timeIntervalSinceReferenceDate) }
            }
            AppIcon(size: 116).shadow(color: Color(hex: 0x1A4B8E).opacity(0.35), radius: 14, y: 9)
        }
    }

    private func pieces(at time: TimeInterval?) -> some View {
        Canvas { context, size in
            for index in 0..<10 {
                // How far this piece is: 0 outside, 1 in the cloud.
                let way = time.map { ($0 / 3.7 + Double(index) * 0.37).truncatingRemainder(dividingBy: 1) } ?? 0.3
                let angle = Angle.degrees(Double(index) * 36 + way * 40).radians, far = 98 - 60 * way, side = 9 * (1 - way * 0.5)
                let center = CGPoint(x: size.width / 2 + cos(angle) * far, y: size.height / 2 + sin(angle) * far)
                context.opacity = way < 0.25 ? way * 3.2 : 0.8 * (1 - way) / 0.75
                context.fill(Path(roundedRect: CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side), cornerRadius: side / 3), with: .color(.accentColor))
            }
        }
    }
}

private struct FolderPicture: View {
    @AppStorage("downloadPath") private var path = ""

    var body: some View {
        VStack(spacing: 6) {
            ZStack(alignment: .bottom) {
                file("ubuntu-24.04.1.iso", "opticaldisc", .gray).rotationEffect(.degrees(-5)).offset(x: -74, y: -84)
                file("Sintel.2010.mkv", "film", .pink).rotationEffect(.degrees(4)).offset(x: 62, y: -98)
                Image(nsImage: NSWorkspace.shared.icon(for: .folder)).resizable().frame(width: 104, height: 104)
            }
            .frame(height: 150, alignment: .bottom)
            Text(((path.isEmpty ? TorrentSettings.downloadPath : path) as NSString).lastPathComponent).fontWeight(.semibold).lineLimit(1)
        }
    }

    private func file(_ name: String, _ symbol: String, _ color: Color) -> some View {
        Label { Text(name) } icon: { Image(systemName: symbol).foregroundStyle(color) }
            .font(.system(size: 11)).padding(.horizontal, 10).padding(.vertical, 7).setupCard(8).fixedSize()
    }
}

private struct LinksPicture: View {
    var body: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 4) { ForEach(0..<3, id: \.self) { _ in Circle().fill(.tertiary).frame(width: 6, height: 6) } }
                Text("Big Buck Bunny").fontWeight(.semibold)
                Capsule().fill(.quaternary).frame(width: 126, height: 5)
                Capsule().fill(.quaternary).frame(width: 88, height: 5)
                Label("Magnet link", systemImage: "link").font(.callout.weight(.medium)).underline().foregroundStyle(.tint).padding(.top, 3)
            }
            .padding(14)
            .setupCard(12)
            Image(systemName: "arrow.right").font(.system(size: 22, weight: .medium)).foregroundStyle(.tint)
            AppIcon(size: 92)
        }
    }
}

private struct MovePicture: View {
    private static let torrents: [(name: String, category: String, progress: Double)] =
        [("Sintel.2010.1080p.BluRay", "Films", 1), ("ubuntu-24.04.1-desktop", "Linux", 1), ("Caminandes.S01.1080p", "TV Shows", 0.64)]

    var body: some View {
        VStack(spacing: 8) {
            ForEach(Self.torrents, id: \.name) { torrent in
                HStack(spacing: 10) {
                    ZStack {
                        Circle().stroke(.quaternary, lineWidth: 4)
                        Circle().trim(from: 0, to: torrent.progress).stroke(.tint, lineWidth: 4).rotationEffect(.degrees(-90))
                    }
                    .frame(width: 14, height: 14)
                    Text(torrent.name).fontWeight(.medium)
                    Spacer()
                    Text(torrent.category).foregroundStyle(.secondary)
                }
                .font(.system(size: 12))
                .padding(.horizontal, 13)
                .padding(.vertical, 11)
                .setupCard()
            }
        }
        .frame(width: 290)
    }
}

private struct NotificationPicture: View {
    var body: some View {
        HStack(spacing: 11) {
            AppIcon(size: 40)
            VStack(alignment: .leading, spacing: 1) {
                HStack {
                    Text("Download Finished").fontWeight(.semibold)
                    Spacer()
                    Text("now").font(.caption).foregroundStyle(.secondary)
                }
                Text("ubuntu-24.04.1-desktop-amd64.iso").lineLimit(1)
            }
        }
        .padding(12)
        .frame(width: 310)
        .setupCard(18)
        .background(alignment: .top) { Color.clear.frame(width: 284, height: 50).setupCard(16).opacity(0.7).offset(y: -11) }
        .background(alignment: .top) { Color.clear.frame(width: 258, height: 50).setupCard(14).opacity(0.45).offset(y: -21) }
        .padding(.top, 16)
    }
}

private struct SharePicture: View {
    @AppStorage("maxRatioEnabled") private var isLimited = false
    @AppStorage("maxRatio") private var ratio = 2.0

    var body: some View {
        let down: CGFloat = isLimited ? min(80, 100 / max(ratio, 0.1)) : 28
        HStack(alignment: .bottom, spacing: 30) {
            bar(down, QB.downloading, "↓ 1 GiB")
            bar(isLimited ? min(down * ratio, 104) : 112, QB.seeding, isLimited ? "↑ \(ratio.formatted(.number.precision(.fractionLength(0...2)))) GiB" : "↑ no limit")
                .mask { LinearGradient(stops: [.init(color: isLimited ? .black : .clear, location: 0), .init(color: .black, location: 0.5)], startPoint: .top, endPoint: .bottom) }
        }
        .frame(height: 150, alignment: .bottom)
        .animation(.easeOut(duration: 0.25), value: isLimited ? ratio : 0)
    }

    private func bar(_ height: CGFloat, _ color: Color, _ text: String) -> some View {
        VStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 8).fill(color).frame(width: 46, height: height)
            Text(text).fontWeight(.semibold).monospacedDigit().fixedSize()
        }
        .frame(width: 74)
    }
}

private struct LookPicture: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            window(.light).offset(x: -66, y: -14).zIndex(scheme == .light ? 1 : 0)
            window(.dark).offset(x: 66, y: 14).zIndex(scheme == .dark ? 1 : 0)
        }
        .animation(.easeOut(duration: 0.25), value: scheme)
    }

    private func window(_ look: ColorScheme) -> some View {
        let isDark = look == .dark, line = isDark ? Color.white.opacity(0.14) : .black.opacity(0.11)
        return HStack(spacing: 0) {
            Color(hex: isDark ? 0x2F2D2C : 0xE8E8EC).frame(width: 46)
            VStack(alignment: .leading, spacing: 9) {
                Capsule().fill(Color.accentColor).frame(width: 96, height: 8)
                Capsule().fill(line).frame(width: 122, height: 8)
                Capsule().fill(line).frame(width: 122, height: 8)
                Capsule().fill(line).frame(width: 78, height: 8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(hex: isDark ? 0x1E1E20 : 0xFFFFFF))
        }
        .frame(width: 196, height: 128)
        .clipShape(.rect(cornerRadius: 11))
        .shadow(color: .black.opacity(0.24), radius: 11, y: 6)
        .scaleEffect(look == scheme ? 1 : 0.88)
        .opacity(look == scheme ? 1 : 0.6)
    }
}

/// A few rows of the list, as they will look.
private struct TablePicture: View {
    @AppStorage(TableLook.key) private var look = TableLook.expanded

    private struct Row {
        var name: String, state: TorrentState, progress = 1.0, size: Int64, down: Int64 = 0, up: Int64 = 0, eta = "", ratio: Double
    }
    private static let rows = [
        Row(name: "Tears.of.Steel.2012.2160p.WEB-DL.DDP5.1.HDR10.x265-VODO", state: .downloading, progress: 0.38, size: 6_871_947_674, down: 9_017_753, up: 419_840, eta: "8m", ratio: 0.12),
        Row(name: "ubuntu-24.04.1-desktop-amd64.iso", state: .uploading, size: 6_335_076_762, up: 2_306_867, ratio: 5.02),
        Row(name: "Pioneer.One.S01E04.720p.x264-VODO", state: .stalledDownloading, progress: 0.09, size: 1_288_490_189, ratio: 0.02),
        Row(name: "Cosmos Laundromat (2015) [1080p] [BluRay] [5.1]", state: .completed, size: 2_362_232_013, ratio: 1.4),
        Row(name: "Sintel.2010.1080p.BluRay.x264-ORCA", state: .uploading, size: 1_181_116_006, up: 1_468_006, ratio: 2.34)
    ]

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 9, verticalSpacing: 0) {
            GridRow {
                ForEach(titles, id: \.self) { Text($0).gridColumnAlignment(["Name", "State", "Progress", "Status"].contains($0) ? .leading : .trailing) }
            }
            .font(.caption).foregroundStyle(.secondary).frame(height: 24)
            ForEach(Self.rows, id: \.name) { row in
                Divider().gridCellUnsizedAxes(.horizontal)
                GridRow { cells(row) }.frame(height: 24)
            }
        }
        .font(.callout)
        .monospacedDigit()
        .lineLimit(1)
        .padding(.horizontal, 12)
        .frame(width: 640)
        .setupCard()
        .animation(nil, value: look)
    }

    private var titles: [String] { look == .minimal ? ["Name", "Size", "State", "Speed", "ETA", "Ratio"] : ["Name", "Size", "Progress", "Status", "Down", "Up", "ETA", "Ratio"] }

    @ViewBuilder
    private func cells(_ row: Row) -> some View {
        let isMinimal = look == .minimal
        HStack(spacing: 6) {
            StatusIcon(state: row.state)
            if isMinimal { TorrentTitle(name: row.name, isQuiet: false) } else { Text(row.name).truncationMode(.middle) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        number(Format.size(row.size))
        if isMinimal {
            StateBar(state: row.state, progress: row.progress).frame(width: 116)
            number(row.down > 0 ? "↓ " + Format.speed(row.down) : row.up > 0 ? "↑ " + Format.speed(row.up) : "", row.down > 0 ? QB.downloading : QB.seeding)
        } else {
            CustomProgressBar(value: row.progress, fill: row.state.progressTint).frame(width: 84)
            Text(row.state.displayName).fixedSize()
            number(row.down > 0 ? Format.speed(row.down) : "", QB.downloading)
            number(row.up > 0 ? Format.speed(row.up) : "", QB.seeding)
        }
        number(row.eta)
        number(Format.ratio(row.ratio))
    }

    private func number(_ text: String, _ color: Color = .primary) -> some View { Text(text).foregroundStyle(color).fixedSize() }
}

private struct MenuBarPicture: View {
    @AppStorage("showMenuBarExtra") private var isShown = true
    private var setting = MenuBarSpeedsSetting()

    var body: some View {
        HStack(spacing: 18) {
            if isShown { Image(nsImage: setting.value.image(download: 9_017_753, upload: 319_488)).scaleEffect(1.15) }
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Text(Date.now, format: .dateTime.weekday().day().month())
                Text(Date.now, format: .dateTime.hour().minute()).monospacedDigit()
            }
            .foregroundStyle(.secondary)
        }
        .font(.system(size: 15))
        .frame(width: 330, height: 50, alignment: .trailing)
        .padding(.trailing, 20)
        .setupCard(14)
    }
}

private struct ReadyPicture: View {
    var body: some View {
        AppIcon(size: 128)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "checkmark").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 38, height: 38).background(Color(hex: 0x1F8A3B), in: .circle)
            }
    }
}
