import SwiftUI

extension View {
    /// Packs a table as closely as qBittorrent does: low rows, narrow gaps between the columns, quiet
    /// titles, and no empty strip around the rows. SwiftUI has no settings for these.
    ///
    /// Use it with the `bordered` table style. SwiftUI sets the style again at every resize, and the
    /// margins of `inset` would make the columns jump.
    /// - Parameter growing: the title of the column that gets the room the others leave.
    /// - Parameter list: another value means other rows, and the table goes back to the top, or to its selected row.
    /// - Parameter rowClicked: a plain click on any row, also on one that is selected already.
    /// - Parameter isPacked: set to true once the table is packed. AppKit squeezes or stretches the columns of
    ///   a new table before that, so only then the widths can be put back, and saved.
    func compactTable(growing: String, rowHeight: CGFloat = 20, list: AnyHashable? = nil, isPacked: Binding<Bool>? = nil, rowClicked: (() -> Void)? = nil) -> some View {
        environment(\.defaultMinListRowHeight, rowHeight)
            .background(CompactTable(rowHeight: rowHeight, growing: growing, list: list, isPacked: isPacked, rowClicked: rowClicked))
    }
}

/// Sits behind the table and looks for the AppKit one in the same place.
private struct CompactTable: NSViewRepresentable {
    let rowHeight: CGFloat
    let growing: String
    let list: AnyHashable?
    let isPacked: Binding<Bool>?
    let rowClicked: (() -> Void)?

    func makeNSView(context: Context) -> Finder { Finder() }

    func updateNSView(_ view: Finder, context: Context) {
        view.rowHeight = rowHeight
        view.growing = growing
        view.rowClicked = rowClicked
        view.isPacked = isPacked
        view.list = list
        view.needsLayout = true
        // The widths were put back in this same update.
        if isPacked?.wrappedValue == true, !view.hasWidthsBack {
            view.hasWidthsBack = true
            DispatchQueue.main.async { view.fitAgain() }
        }
    }

    final class Finder: NSView {
        var rowHeight: CGFloat = 20
        var growing = ""
        var rowClicked: (() -> Void)?
        var isPacked: Binding<Bool>?
        var hasWidthsBack = false
        var list: AnyHashable? {
            // The rows change after this view.
            didSet { if oldValue != nil, list != oldValue { DispatchQueue.main.async { [weak self] in self?.showStart() } } }
        }
        private var clicks: Any?
        private weak var table: NSTableView?
        /// The room and the number of columns at the last fit.
        private var fitted: (width: CGFloat, columns: Int)?
        private var insets: NSKeyValueObservation?
        private var tries = 0

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            watchClicks()
            tries = 0
            lookAgain(after: 0)
        }

        /// The table is put in the window after this view, sometimes a moment later. Nothing tells when.
        private func lookAgain(after delay: TimeInterval) {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, window != nil else { return }
                pack()
                guard table == nil, tries < 40 else { return }
                tries += 1
                lookAgain(after: 0.05)
            }
        }

        override func layout() {
            super.layout()
            pack()
        }

        /// The selection tells nothing about a click on a row that is selected already.
        private func watchClicks() {
            clicks.map(NSEvent.removeMonitor)
            clicks = nil
            guard window != nil else { return }
            clicks = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                MainActor.assumeIsolated { self?.noteClick(event) }
                return event
            }
        }

        private func noteClick(_ event: NSEvent) {
            guard rowClicked != nil, let table, event.window == window, window?.attachedSheet == nil, event.modifierFlags.isDisjoint(with: [.command, .shift, .control]),
                  RightClickSelection.table(under: event) === table else { return }
            let row = table.row(at: table.convert(event.locationInWindow, from: nil))
            guard row >= 0, table.rowView(atRow: row, makeIfNecessary: false)?.isGroupRowStyle != true else { return }
            // In this mode it runs after the button is up. A row that was dragged away wasn't clicked.
            let start = NSEvent.mouseLocation
            RunLoop.main.perform(inModes: [.default]) { [weak self] in
                MainActor.assumeIsolated {
                    let end = NSEvent.mouseLocation
                    if hypot(end.x - start.x, end.y - start.y) < 5 { self?.rowClicked?() }
                }
            }
        }

        @objc private func pack() {
            if table?.window == nil { adopt(find()) }
            guard let table else { return }
            // First, because the changes below make AppKit share the free room among all columns.
            if table.columnAutoresizingStyle != .noColumnAutoresizing { table.columnAutoresizingStyle = .noColumnAutoresizing }
            if table.style != .fullWidth { table.style = .fullWidth }
            let gaps = NSSize(width: 8, height: 0)
            if table.intercellSpacing != gaps { table.intercellSpacing = gaps }
            if table.usesAutomaticRowHeights { table.usesAutomaticRowHeights = false }
            if table.rowHeight != rowHeight { table.rowHeight = rowHeight }
            if let header = table.headerView, !(header is QuietHeader) { table.headerView = QuietHeader(frame: header.frame) }
            if let scroll = table.enclosingScrollView, scroll.borderType != .noBorder { scroll.borderType = .noBorder }
            fit(table)
            // The titles get their new place after this.
            DispatchQueue.main.async { [weak table] in (table?.headerView as? QuietHeader)?.checkPlace() }
        }

        func fitAgain() {
            fitted?.width = 0
            pack()
        }

        private func adopt(_ found: NSTableView?) {
            NotificationCenter.default.removeObserver(self)
            table = found
            fitted = nil
            insets = nil
            guard let scroll = found?.enclosingScrollView else { return }
            let clip = scroll.contentView
            // In the same step as the resize, so the columns never show in a wrong place.
            clip.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(pack), name: NSView.frameDidChangeNotification, object: clip)
            insets = scroll.observe(\.contentInsets) { [weak self] _, _ in MainActor.assumeIsolated { self?.pack() } }
        }

        /// Gives one column the room that the others leave. Only when that room changes, so a
        /// column can still be made wider by hand.
        private func fit(_ table: NSTableView) {
            guard let scroll = table.enclosingScrollView else { return }
            // The table also runs under the sidebar, and that part is not room.
            let room = scroll.contentView.bounds.width - scroll.contentInsets.left - scroll.contentInsets.right
            guard room > 0 else { return }
            let columns = table.tableColumns.filter { !$0.isHidden }
            guard let column = columns.first(where: { $0.title == growing }), let last = columns.last,
                  fitted?.width != room || fitted?.columns != columns.count else { return }
            let isFirst = fitted == nil
            if isFirst {
                // AppKit can have shared the free room already. Take that part back from the other columns.
                let others = columns.filter { $0 != column }
                let shared = others.map { $0.width - $0.minWidth }.min() ?? 0
                for other in others {
                    let width = other.width - shared
                    // The shares differ by a point or two, which would add up from one launch to the next.
                    other.width = width < other.minWidth + 3 ? other.minWidth : width
                }
            }
            fitted = (room, columns.count)
            let end = table.rect(ofColumn: table.column(withIdentifier: last.identifier)).maxX
            let width = max(column.minWidth, column.width + room - end)
            if column.width != width { column.width = width }
            // Columns that don't fit in a narrow window: AppKit opens the list at their right end, without the names.
            if isFirst {
                DispatchQueue.main.async { [weak self] in
                    Self.showStart(of: scroll)
                    if self?.isPacked?.wrappedValue == false { self?.isPacked?.wrappedValue = true }
                }
            }
        }

        private func showStart() {
            guard let table, let scroll = table.enclosingScrollView else { return }
            scroll.scrollToTop()
            if let row = table.selectedRowIndexes.first { table.scrollRowToVisible(row) }
        }

        private static func showStart(of scroll: NSScrollView) {
            let clip = scroll.contentView, start = -scroll.contentInsets.left
            guard clip.bounds.minX > start else { return }
            clip.scroll(to: NSPoint(x: start, y: clip.bounds.minY))
            scroll.reflectScrolledClipView(clip)
        }

        private func find() -> NSTableView? {
            guard window != nil else { return nil }
            let place = convert(bounds, to: nil)
            func tables(in view: NSView) -> [NSTableView] { (view as? NSTableView).map { [$0] } ?? view.subviews.flatMap(tables) }
            var parent = superview
            while let view = parent {
                if let found = tables(in: view).first(where: { ($0.enclosingScrollView ?? $0).convert(($0.enclosingScrollView ?? $0).bounds, to: nil).intersects(place) }) { return found }
                parent = view.superview
            }
            return nil
        }
    }
}

extension NSScrollView {
    func scrollToTop() {
        // The clip view's own inset, because that one also counts the titles above a table.
        contentView.scroll(to: NSPoint(x: contentView.bounds.minX, y: -contentView.contentInsets.top))
        reflectScrolledClipView(contentView)
    }
}
