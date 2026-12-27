import SwiftUI

/// Where the tiles of the wall are, also those that are scrolled away and have no view.
struct WallLayout: Equatable {
    static let margin: CGFloat = 14, spacing: CGFloat = 8, rowSpacing: CGFloat = 10

    let columns: Int
    /// Of everything that scrolls, with the margins.
    let width: CGFloat

    static func columns(in width: CGFloat) -> Int {
        max(1, Int((width - 2 * margin + spacing) / (PosterTile.size.width + spacing)))
    }

    func frame(of index: Int) -> CGRect {
        let cell = (width - 2 * Self.margin - CGFloat(columns - 1) * Self.spacing) / CGFloat(columns)
        return CGRect(x: Self.margin + CGFloat(index % columns) * (cell + Self.spacing) + (cell - PosterTile.size.width) / 2,
                      y: Self.margin + CGFloat(index / columns) * (PosterTile.size.height + Self.rowSpacing),
                      width: PosterTile.size.width, height: PosterTile.size.height)
    }

    func index(at point: CGPoint, of count: Int) -> Int? { near(point.y...point.y, of: count).first { frame(of: $0).contains(point) } }

    /// The ones whose picture or text the rectangle touches. The space around them isn't enough, as in Finder.
    func indices(in rect: CGRect, of count: Int) -> [Int] {
        near(rect.minY...rect.maxY, of: count).filter { frame(of: $0).insetBy(dx: PosterTile.margin, dy: PosterTile.margin).intersects(rect) }
    }

    private func near(_ heights: ClosedRange<CGFloat>, of count: Int) -> Range<Int> {
        let row = PosterTile.size.height + Self.rowSpacing
        let first = max(0, Int((heights.lowerBound - Self.margin) / row)) * columns
        let end = (max(0, Int((heights.upperBound - Self.margin) / row)) + 1) * columns
        return min(first, count)..<min(end, count)
    }
}

/// The rectangle that is dragged over the wall. The selection itself changes when the drag ends:
/// the details would open during it, and move the posters.
@MainActor @Observable
final class WallBand {
    static let space = "wall"

    private(set) var rect: CGRect?
    /// What would be selected if the drag ended now.
    private(set) var picked: Set<Torrent.ID>?

    @ObservationIgnored var columns = 1
    @ObservationIgnored var visibleHeight: CGFloat = 0
    /// Everything that scrolls, seen from the part that shows.
    @ObservationIgnored var content = CGRect.zero { didSet { if content != oldValue { update() } } }
    @ObservationIgnored private var drag: Drag?
    @ObservationIgnored private var scrolling: Task<Void, Never>?

    private struct Drag {
        /// In the content, and the pointer in the part that shows: it stays there while the wall scrolls.
        let start: CGPoint
        var pointer: CGPoint
        let keys: NSEvent.ModifierFlags
        let selection: Set<Torrent.ID>
        let model: AppModel
        weak var scrollView: NSScrollView?
    }

    var layout: WallLayout { WallLayout(columns: columns, width: content.width) }

    func move(from start: CGPoint, to pointer: CGPoint, in model: AppModel, _ scrollView: NSScrollView?) {
        if drag == nil {
            drag = Drag(start: CGPoint(x: start.x - content.minX, y: start.y - content.minY), pointer: pointer,
                        keys: NSEvent.modifierFlags.union(NSApp.currentEvent?.modifierFlags ?? []),
                        selection: model.selection, model: model, scrollView: scrollView)
        }
        drag?.pointer = pointer
        update()
        scrollAtEdge()
    }

    /// Gives what is selected now. Also for a drag that was broken off.
    func end() -> Set<Torrent.ID>? {
        defer {
            scrolling?.cancel()
            scrolling = nil
            drag = nil
            rect = nil
            picked = nil
        }
        return picked
    }

    private func update() {
        guard let drag else { return }
        let to = CGPoint(x: drag.pointer.x - content.minX, y: drag.pointer.y - content.minY)
        let all = CGRect(x: min(drag.start.x, to.x), y: min(drag.start.y, to.y), width: abs(to.x - drag.start.x), height: abs(to.y - drag.start.y))
            .intersection(CGRect(origin: .zero, size: content.size))
        rect = all.isNull ? nil : all
        let torrents = drag.model.filteredTorrents
        let touched = Set((all.isNull ? [] : layout.indices(in: all, of: torrents.count)).map { torrents[$0].id })
        let new = drag.keys.contains(.command) ? drag.selection.symmetricDifference(touched)
            : drag.keys.contains(.shift) ? drag.selection.union(touched) : touched
        if new != picked { picked = new }
    }

    /// Scrolls while the pointer is above or below the wall, faster further away.
    private func scrollAtEdge() {
        guard edgeSpeed != 0 else { scrolling?.cancel(); scrolling = nil; return }
        guard scrolling == nil else { return }
        scrolling = Task { [weak self] in
            while !Task.isCancelled, let self, self.edgeSpeed != 0, let scrollView = self.drag?.scrollView {
                let clip = scrollView.contentView
                clip.scroll(to: clip.constrainBoundsRect(clip.bounds.offsetBy(dx: 0, dy: self.edgeSpeed)).origin)
                scrollView.reflectScrolledClipView(clip)
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    private var edgeSpeed: CGFloat {
        guard let y = drag?.pointer.y else { return 0 }
        let beyond = y < 0 ? y : max(0, y - visibleHeight)
        return beyond == 0 ? 0 : (beyond < 0 ? -1 : 1) * min(20, max(2, abs(beyond) / 5))
    }
}

/// Grey and see-through, as in Finder.
struct BandRectangle: View {
    let band: WallBand

    var body: some View {
        if let rect = band.rect {
            Rectangle().fill(.primary.opacity(0.08))
                .overlay { Rectangle().strokeBorder(.primary.opacity(0.35), lineWidth: 1) }
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX, y: rect.minY)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
