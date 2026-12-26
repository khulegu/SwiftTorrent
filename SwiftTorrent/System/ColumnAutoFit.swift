import SwiftUI

/// A double click on the line between two column titles makes the left column as wide as what is
/// in it, as in Finder. AppKit asks a table's delegate for that width, and SwiftUI's has no answer.
@MainActor
enum ColumnAutoFit {
    private static var monitor: Any?

    static func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            MainActor.assumeIsolated { event.clickCount == 2 && handles(event) } ? nil : event
        }
    }

    private static func handles(_ event: NSEvent) -> Bool {
        guard let content = event.window?.contentView else { return false }
        var view = content.hitTest(content.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow)
        // On newer systems every title is a view of its own in the header.
        while let current = view, !(current is NSTableHeaderView) { view = current.superview }
        guard let header = view as? NSTableHeaderView, let table = header.tableView else { return false }
        let x = header.convert(event.locationInWindow, from: nil).x
        guard let index = table.tableColumns.indices.first(where: {
            let column = table.tableColumns[$0]
            // The same few points where a drag works.
            return !column.isHidden && column.resizingMask.contains(.userResizingMask) && (-3...1.5).contains(x - header.headerRect(ofColumn: $0).maxX)
        }) else { return false }
        fit(index, of: table)
        return true
    }

    private static func fit(_ index: Int, of table: NSTableView) {
        let column = table.tableColumns[index]
        // A very long list: only the rows on screen, because the others have to be made first.
        let visible = table.rows(in: table.visibleRect)
        let rows = table.numberOfRows <= 300 ? 0..<table.numberOfRows : visible.lowerBound..<min(visible.upperBound, table.numberOfRows)
        var width = column.headerCell.cellSize.width
        // Room for the arrow, so sorting by this column doesn't cut its title.
        if column.sortDescriptorPrototype != nil { width += 14 }
        for row in rows {
            // The title of a group runs through all columns.
            guard table.rowView(atRow: row, makeIfNecessary: false)?.isGroupRowStyle != true,
                  let cell = table.view(atColumn: index, row: row, makeIfNecessary: true), let host = host(in: cell) else { continue }
            cell.layoutSubtreeIfNeeded()   // or the margins are still those of the old width
            width = max(width, host.idealWidth + cell.frame.width - host.frame.width)
        }
        column.width = min(max(ceil(width), column.minWidth), column.maxWidth)
    }

    private static func host(in view: NSView) -> (any MeasurableHost)? {
        (view as? any MeasurableHost) ?? view.subviews.lazy.compactMap(host).first
    }
}

/// Any hosting view, whatever is in it.
@MainActor
private protocol MeasurableHost: NSView {
    var sizingOptions: NSHostingSizingOptions { get set }
}

extension NSHostingView: MeasurableHost {}

private extension MeasurableHost {
    /// The width at which nothing is cut. In a table the view doesn't tell it unless asked.
    var idealWidth: CGFloat {
        let options = sizingOptions
        sizingOptions = .intrinsicContentSize
        defer { sizingOptions = options }
        return max(0, intrinsicContentSize.width)
    }
}
