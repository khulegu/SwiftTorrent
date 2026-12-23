import SwiftUI

/// How the torrents are shown.
enum ListStyle: String, CaseIterable, Identifiable {
    case list, posters
    static let key = "torrentListStyle"
    static var current: Self { Self(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .list }
    var id: Self { self }
    var label: String { self == .list ? "List" : "Posters" }
    var symbol: String { self == .list ? "list.bullet" : "square.grid.2x2" }
}

/// The torrents as a wall of posters. Clicks, keys and menus do the same as in the list.
struct PosterWall: View {
    @Environment(AppModel.self) private var model
    /// Where a range starts, and which one the arrow keys move from.
    @State private var anchor: Torrent.ID?
    @State private var current: Torrent.ID?
    @State private var pointer = WallPointer()
    @FocusState private var isFocused: Bool

    private static let tileWidth: CGFloat = 128, spacing: CGFloat = 8, margin: CGFloat = 14

    var body: some View {
        let torrents = model.filteredTorrents
        GeometryReader { area in
            let columns = max(1, Int((area.size.width - 2 * Self.margin + Self.spacing) / (Self.tileWidth + Self.spacing)))
            ScrollViewReader { scroller in
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: Self.tileWidth), spacing: Self.spacing), count: columns), spacing: 10) {
                        ForEach(torrents) { torrent in
                            PosterTile(torrent: torrent, poster: PosterStore.shared.poster(for: torrent), isSelected: model.selection.contains(torrent.id))
                                .background(TileMarker(id: torrent.id, pointer: pointer))
                                .draggable(TorrentDrag(id: torrent.id))
                                .simultaneousGesture(TapGesture(count: 2).onEnded { model.doubleClick(torrent.id) })
                                .simultaneousGesture(TapGesture().onEnded { click(torrent.id, in: torrents) })
                                .accessibilityAction { click(torrent.id, in: torrents) }
                                // Outside the gestures, or a click on a button would select the torrent too.
                                .modifier(PosterButtons(model: model, id: torrent.id))
                                .id(torrent.id)
                        }
                    }
                    .padding(Self.margin)
                    .frame(maxWidth: .infinity, minHeight: area.size.height, alignment: .top)
                    .background { Color.clear.contentShape(.rect).onTapGesture { model.selection = []; isFocused = true } }
                }
                .contextMenu { WallMenu(model: model) }
                .focusable()
                .focusEffectDisabled()
                .focused($isFocused)
                .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                    let step = switch press.key { case .leftArrow: -1; case .rightArrow: 1; case .upArrow: -columns; default: columns }
                    return move(step, isExtending: press.modifiers.contains(.shift), in: torrents, scroller)
                }
                .onDeleteCommand { model.requestRemoval(model.selectionSummary.ids) }
                .onCommand(#selector(NSResponder.selectAll(_:))) { model.selection = Set(torrents.map(\.id)) }
                .onChange(of: model.listFocusCount) { isFocused = true }
                .onChange(of: model.revealCount) { if let id = model.selectionSummary.primary { scroller.scrollTo(id) } }
            }
        }
        .selectsInInactiveWindow()
        .background(Color(nsColor: .controlBackgroundColor))
        .background(TileMarker(id: nil, pointer: pointer))
        .onAppear { pointer.start { select($0) } }
        .onDisappear { pointer.stop() }
        .safeAreaInset(edge: .top, spacing: 0) { if !PosterStore.shared.isOn, !model.torrents.isEmpty { PostersOffBar() } }
    }

    private func click(_ id: Torrent.ID, in torrents: [Torrent]) {
        isFocused = true
        let keys = NSEvent.modifierFlags.union(NSApp.currentEvent?.modifierFlags ?? [])
        if keys.contains(.command) {
            model.selection.formSymmetricDifference([id])
            anchor = id
        } else if keys.contains(.shift), let anchor {
            model.selection = range(anchor, id, in: torrents)
        } else {
            model.selection = [id]
            anchor = id
            model.torrentClicked()
        }
        current = id
    }

    /// A right click selects what is under it before the menu opens, as in the list.
    private func select(_ id: Torrent.ID?) {
        guard let id else { model.selection = []; return }
        guard !model.selection.contains(id) else { return }
        model.selection = [id]
        anchor = id
        current = id
    }

    private func move(_ step: Int, isExtending: Bool, in torrents: [Torrent], _ scroller: ScrollViewProxy) -> KeyPress.Result {
        guard !torrents.isEmpty else { return .ignored }
        let start = (current.flatMap { model.selection.contains($0) ? $0 : nil } ?? model.selectionSummary.primary)
            .flatMap { id in torrents.firstIndex { $0.id == id } }
        let next = start.map { $0 + step } ?? 0
        guard torrents.indices.contains(next) else { return .handled }
        let id = torrents[next].id
        if isExtending, let from = anchor ?? start.map({ torrents[$0].id }) {
            anchor = from
            model.selection = range(from, id, in: torrents)
        } else {
            model.selection = [id]
            anchor = id
        }
        current = id
        scroller.scrollTo(id)
        return .handled
    }

    private func range(_ from: Torrent.ID, _ to: Torrent.ID, in torrents: [Torrent]) -> Set<Torrent.ID> {
        guard let a = torrents.firstIndex(where: { $0.id == from }), let b = torrents.firstIndex(where: { $0.id == to }) else { return [to] }
        return Set(torrents[min(a, b)...max(a, b)].map(\.id))
    }
}

private extension View {
    /// The first click on a window behind another one also selects, as in the list. Before macOS 15
    /// it only brings the window to the front.
    @ViewBuilder
    func selectsInInactiveWindow() -> some View {
        if #available(macOS 15, *) { allowsWindowActivationEvents(true) } else { self }
    }
}

/// Knows what is under the pointer when a right click comes, before SwiftUI makes the menu.
@MainActor
private final class WallPointer {
    /// One behind every tile, and one without an id behind the whole wall.
    private let markers = NSHashTable<TileMarker.Marker>.weakObjects()
    private var monitor: Any?

    func add(_ marker: TileMarker.Marker) { markers.add(marker) }

    func start(_ select: @escaping (Torrent.ID?) -> Void) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { [weak self] event in
            if let self, event.type == .rightMouseDown || event.modifierFlags.contains(.control), event.window?.attachedSheet == nil {
                let under = self.markers(at: event.locationInWindow, in: event.window)
                if !under.isEmpty, !ListCover.isAt(event.locationInWindow, in: event.window) { select(under.lazy.compactMap(\.id).first) }
            }
            return event
        }
    }

    func stop() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
    }

    func markers(at point: NSPoint, in window: NSWindow?) -> [TileMarker.Marker] {
        guard let window else { return [] }
        return markers.allObjects.filter { $0.window === window && $0.visibleRect.contains($0.convert(point, from: nil)) }
    }
}

private struct TileMarker: NSViewRepresentable {
    let id: Torrent.ID?
    let pointer: WallPointer

    func makeNSView(context: Context) -> Marker {
        let marker = Marker()
        marker.id = id
        pointer.add(marker)
        return marker
    }
    func updateNSView(_ marker: Marker, context: Context) { marker.id = id }

    final class Marker: NSView {
        var id: Torrent.ID?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

private struct WallMenu: View {
    let model: AppModel

    var body: some View {
        Group {
            if model.selectionSummary.isEmpty {
                Button("Open Torrent File…", systemImage: "doc.badge.plus") { model.chooseTorrentFiles() }
                Button("Add Torrent Link…", systemImage: "link") { model.addLink() }
            } else {
                TorrentActions(model: model, summary: model.selectionSummary)
            }
        }
        .labelStyle(.titleAndIcon)
    }
}

/// Start or Stop, and the menu, on the poster under the pointer. As on an album in Music.
private struct PosterButtons: ViewModifier {
    let model: AppModel
    let id: Torrent.ID
    @State private var isHovered = false
    /// The glass is only made for posters that were pointed at. It stays, so that its menu isn't cut off when the pointer leaves.
    @State private var wasHovered = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if wasHovered {
                    buttons
                        .frame(width: PosterTile.posterWidth, height: PosterTile.posterWidth * 1.5, alignment: .bottom)
                        .padding(.top, PosterTile.margin)
                        .opacity(isHovered ? 1 : 0)
                        .allowsHitTesting(isHovered)
                        .accessibilityHidden(!isHovered)
                }
            }
            .onHover { inside in
                if inside { wasHovered = true }
                withAnimation(.easeOut(duration: 0.15)) { isHovered = inside }
            }
    }

    private var buttons: some View {
        let summary = model.summary(of: [id])
        return HStack {
            Button { summary.canStart ? model.start([id]) : model.stop([id]) } label: {
                Image(systemName: summary.canStart ? "play.fill" : "stop.fill").modifier(PictureButtonGlass())
            }
            .help(summary.canStart ? "Start" : "Stop")
            .accessibilityLabel(summary.canStart ? "Start" : "Stop")
            Spacer()
            // Like a right click: on one of several selected torrents it is about all of them.
            Menu {
                TorrentActions(model: model, summary: model.selection.contains(id) ? model.selectionSummary : summary).labelStyle(.titleAndIcon)
            } label: {
                Image(systemName: "ellipsis").modifier(PictureButtonGlass())
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("More")
            .accessibilityLabel("More")
        }
        .buttonStyle(.plain)
        .padding(7)
    }
}

private struct PosterTile: View {
    static let posterWidth: CGFloat = 108, margin: CGFloat = 8

    let torrent: Torrent
    let poster: Poster?
    let isSelected: Bool

    private var status: String {
        torrent.progress < 1 ? "\(torrent.statusLabel), \(Format.percent(torrent.progress))" : torrent.statusLabel
    }

    /// "Sintel" and not "Sintel.2010.1080p", also without a poster.
    private var title: String { poster?.title ?? PosterStore.shared.guess(torrent)?.title ?? torrent.name }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        VStack(spacing: 2) {
            PosterImage(poster: poster, width: Self.posterWidth).padding(.bottom, 4)
            Text(title).font(.callout.weight(.medium)).lineLimit(1)
            Text(status).font(.caption).foregroundStyle(torrent.state.tint).lineLimit(1)
            Capsule().fill(.quaternary).frame(width: 108, height: 4)
                .overlay(alignment: .leading) { Capsule().fill(torrent.state.progressTint).frame(width: 108 * min(max(torrent.progress, 0), 1)) }
                .clipShape(.capsule)
                .padding(.top, 2)
        }
        .frame(width: 112)
        .padding(Self.margin)
        .background(isSelected ? AnyShapeStyle(Color.accentColor.opacity(0.18)) : AnyShapeStyle(.clear), in: shape)
        .overlay { if isSelected { shape.strokeBorder(Color.accentColor, lineWidth: 2) } }
        .contentShape(shape)
        .help(torrent.name)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(status)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Without posters the wall is only icons, so it says how to get them, and what that sends.
private struct PostersOffBar: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "photo.on.rectangle.angled").foregroundStyle(.secondary)
            Text("Posters are off. To find them, SwiftTorrent sends the titles of films, TV shows and games to TMDB, TVmaze and Steam. Private torrents are never sent.")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Turn On") { PosterStore.shared.isOn = true }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }
}

#Preview {
    PosterWall()
        .environment(AppModel.withSelection())
        .frame(width: 640, height: 480)
}
