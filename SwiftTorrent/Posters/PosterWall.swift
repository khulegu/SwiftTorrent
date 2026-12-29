import SwiftUI

/// How the torrents are shown.
enum ListStyle: String, CaseIterable, Identifiable {
    case list, posters
    static let key = "torrentListStyle"
    /// The posters are an experiment: without it there is only the list.
    @MainActor static var current: Self { (Self(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .list).shown }
    @MainActor var shown: Self { PosterStore.shared.isOn ? self : .list }
    var id: Self { self }
    var label: String { self == .list ? "List" : "Posters" }
    var symbol: String { self == .list ? "list.bullet" : "square.grid.2x2" }
}

/// The torrents as a wall of posters. Clicks, keys and menus do the same as in the list.
struct PosterWall: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // Apart from everything that reads the torrents. They change every second, and the menu would be
        // built again while it is open, which closes its submenu.
        PosterGrid().contextMenu { WallMenu(model: model) }
    }
}

private struct PosterGrid: View {
    @Environment(AppModel.self) private var model
    /// Where a range starts, and which one the arrow keys move from.
    @State private var anchor: Torrent.ID?
    @State private var current: Torrent.ID?
    @State private var pointer = WallPointer()
    @State private var band = WallBand()
    @GestureState private var isBanding = false
    @FocusState private var isFocused: Bool

    var body: some View {
        GeometryReader { area in
            let columns = WallLayout.columns(in: area.size.width)
            ScrollViewReader { scroller in
                ScrollView {
                    PosterTiles(columns: columns, pointer: pointer, band: band, click: click)
                        .padding(WallLayout.margin)
                        .frame(maxWidth: .infinity, minHeight: area.size.height, alignment: .top)
                        .background { space }
                        .overlay(alignment: .topLeading) { BandRectangle(band: band) }
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(WallBand.space)) } action: { band.content = $0 }
                }
                .coordinateSpace(.named(WallBand.space))
                .onChange(of: columns, initial: true) { band.columns = columns }
                .onChange(of: area.size.height, initial: true) { band.visibleHeight = area.size.height }
                .focusable()
                .focusEffectDisabled()
                .focused($isFocused)
                .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                    let step = switch press.key { case .leftArrow: -1; case .rightArrow: 1; case .upArrow: -columns; default: columns }
                    return move(step, isExtending: press.modifiers.contains(.shift), scroller)
                }
                .onDeleteCommand { model.requestRemoval(model.selectionSummary.ids) }
                .onCommand(#selector(NSResponder.selectAll(_:))) { model.selection = Set(model.filteredTorrents.map(\.id)) }
                // The wall stays when the window goes to another computer, and with it the keyboard focus.
                .onChange(of: ObjectIdentifier(model), initial: true) { before, now in
                    pointer.start { select($0) }
                    guard before != now else { return }
                    anchor = nil
                    current = nil
                    _ = band.end()
                    let selected = model.selectionSummary.primary
                    // The posters change after this.
                    DispatchQueue.main.async {
                        pointer.scrollView?.scrollToTop()
                        if let selected { scroller.scrollTo(selected) }
                    }
                }
                .onChange(of: model.revealCount) { if let id = model.selectionSummary.primary { scroller.scrollTo(id) } }
            }
        }
        .selectsInInactiveWindow()
        .background(Color(nsColor: .controlBackgroundColor))
        .background(TileMarker(id: nil, pointer: pointer))
        .onDisappear { pointer.stop() }
        .safeAreaInset(edge: .top, spacing: 0) { PostersOffBar() }
    }

    /// Between and around the posters. It stays while the wall scrolls, so a drag that began here goes on.
    private var space: some View {
        Color.clear.contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named(WallBand.space))
                .updating($isBanding) { _, isBanding, _ in isBanding = true }
                .onChanged { band.move(from: $0.startLocation, to: $0.location, in: model, pointer.scrollView) })
            .simultaneousGesture(SpatialTapGesture(count: 2).onEnded { tap in tile(at: tap.location).map(model.doubleClick) })
            .simultaneousGesture(SpatialTapGesture().onEnded { tap in
                if let id = tile(at: tap.location) { click(id) } else { model.selection = []; isFocused = true }
            })
            // Not at the end of the gesture, which doesn't come when something breaks the drag off.
            .onChange(of: isBanding) { if !isBanding { endBand() } }
    }

    private func tile(at point: CGPoint) -> Torrent.ID? {
        let torrents = model.filteredTorrents
        return band.layout.index(at: point, of: torrents.count).map { torrents[$0].id }
    }

    private func endBand() {
        guard let picked = band.end() else { return }
        isFocused = true
        model.selection = picked
        anchor = model.selectionSummary.primary
        current = anchor
    }

    private func click(_ id: Torrent.ID) {
        isFocused = true
        let keys = NSEvent.modifierFlags.union(NSApp.currentEvent?.modifierFlags ?? [])
        if keys.contains(.command) {
            model.selection.formSymmetricDifference([id])
            anchor = id
        } else if keys.contains(.shift), let anchor {
            model.selection = range(anchor, id)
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

    private func move(_ step: Int, isExtending: Bool, _ scroller: ScrollViewProxy) -> KeyPress.Result {
        let torrents = model.filteredTorrents
        guard !torrents.isEmpty else { return .ignored }
        let start = (current.flatMap { model.selection.contains($0) ? $0 : nil } ?? model.selectionSummary.primary)
            .flatMap { id in torrents.firstIndex { $0.id == id } }
        let next = start.map { $0 + step } ?? 0
        guard torrents.indices.contains(next) else { return .handled }
        let id = torrents[next].id
        if isExtending, let from = anchor ?? start.map({ torrents[$0].id }) {
            anchor = from
            model.selection = range(from, id)
        } else {
            model.selection = [id]
            anchor = id
        }
        current = id
        scroller.scrollTo(id)
        return .handled
    }

    private func range(_ from: Torrent.ID, _ to: Torrent.ID) -> Set<Torrent.ID> {
        let torrents = model.filteredTorrents
        guard let a = torrents.firstIndex(where: { $0.id == from }), let b = torrents.firstIndex(where: { $0.id == to }) else { return [to] }
        return Set(torrents[min(a, b)...max(a, b)].map(\.id))
    }
}

private struct PosterTiles: View {
    @Environment(AppModel.self) private var model
    let columns: Int
    let pointer: WallPointer
    let band: WallBand
    let click: (Torrent.ID) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: PosterTile.size.width), spacing: WallLayout.spacing), count: columns),
                  spacing: WallLayout.rowSpacing) {
            ForEach(model.filteredTorrents) { torrent in
                PosterTile(torrent: torrent, poster: PosterStore.shared.poster(for: torrent), isSelected: (band.picked ?? model.selection).contains(torrent.id))
                    .background(TileMarker(id: torrent.id, pointer: pointer))
                    .draggable(TorrentDrag(id: torrent.id))
                    .simultaneousGesture(TapGesture(count: 2).onEnded { model.doubleClick(torrent.id) })
                    .simultaneousGesture(TapGesture().onEnded { click(torrent.id) })
                    .accessibilityAction { click(torrent.id) }
                    // Outside the gestures, or a click on a button would select the torrent too.
                    .modifier(PosterButtons(model: model, id: torrent.id) { pointer.openMenu(of: torrent.id) })
                    .id(torrent.id)
            }
        }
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

    var scrollView: NSScrollView? { markers.allObjects.lazy.compactMap { $0.window == nil ? nil : $0.enclosingScrollView }.first }

    func start(_ select: @escaping (Torrent.ID?) -> Void) {
        stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { [weak self] event in
            if let self, event.type == .rightMouseDown || event.modifierFlags.contains(.control), let window = event.window, window.attachedSheet == nil,
               // The posters go on under the toolbar.
               event.locationInWindow.y < window.contentLayoutRect.maxY {
                let under = self.markers(at: event.locationInWindow, in: window)
                if !under.isEmpty, !ListCover.isAt(event.locationInWindow, in: window) {
                    select(under.lazy.compactMap(\.id).first)
                    // Or the menu opens as it was for the torrents selected before.
                    window.contentView?.layoutSubtreeIfNeeded()
                }
            }
            return event
        }
    }

    func stop() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
    }

    /// As a right click on the button with the dots, also when it was pressed without the pointer.
    func openMenu(of id: Torrent.ID) {
        guard let marker = markers.allObjects.first(where: { $0.id == id && $0.window != nil }), let window = marker.window else { return }
        let top = marker.isFlipped ? marker.bounds.minY : marker.bounds.maxY, down: CGFloat = marker.isFlipped ? 1 : -1
        let dots = NSPoint(x: marker.bounds.midX + PosterTile.posterWidth / 2 - 21, y: top + down * (PosterTile.margin + PosterTile.posterWidth * 1.5 - 21))
        for type in [NSEvent.EventType.rightMouseDown, .rightMouseUp] {
            NSEvent.mouseEvent(with: type, location: marker.convert(dots, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1).map { NSApp.postEvent($0, atStart: false) }
        }
    }

    func markers(at point: NSPoint, in window: NSWindow?) -> [TileMarker.Marker] {
        guard let window else { return [] }
        return markers.allObjects.filter { $0.window === window && $0.shows(point) }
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
    let openMenu: () -> Void
    @State private var isHovered = false
    /// The glass is only made for posters that were pointed at.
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
            // The same as a right click on the poster.
            Button(action: openMenu) { Image(systemName: "ellipsis").modifier(PictureButtonGlass()) }
                .help("More")
                .accessibilityLabel("More")
        }
        .buttonStyle(.plain)
        .padding(7)
    }
}

struct PosterTile: View {
    static let posterWidth: CGFloat = 108, margin: CGFloat = 8
    /// All the same, so that the wall knows where each one is.
    static let size = CGSize(width: 128, height: 222)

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
        .frame(width: Self.size.width - 2 * Self.margin, height: Self.size.height - 2 * Self.margin)
        // Without the space around it, where a drag draws the rectangle. The box of a selected one moves the torrent.
        .contentShape(.rect)
        .padding(Self.margin)
        .background(isSelected ? AnyShapeStyle(Color.accentColor.opacity(0.18)) : AnyShapeStyle(.clear), in: shape)
        .overlay { if isSelected { shape.strokeBorder(Color.accentColor, lineWidth: 2) } }
        .help(torrent.name)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(status)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Without posters the wall is only icons, so it says how to get them, and what that sends.
private struct PostersOffBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if !PosterStore.shared.isOn, !model.torrents.isEmpty { bar }
    }

    private var bar: some View {
        HStack(spacing: 10) {
            Image(systemName: "photo.on.rectangle.angled").foregroundStyle(.secondary)
            Text("Posters are off. To find them, SwiftTorrent sends the titles of films, TV shows and games to TMDB, TVmaze and Steam. Private torrents are never sent.")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Turn On") { PosterStore.shared.isOn = true }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(.bar)
        .background(ListCover())
        .overlay(alignment: .bottom) { Divider() }
    }
}

#Preview {
    PosterWall()
        .environment(AppModel.withSelection())
        .frame(width: 640, height: 480)
}
