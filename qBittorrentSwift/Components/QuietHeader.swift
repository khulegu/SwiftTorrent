import AppKit

/// The titles above a table: small and grey, in line with the values below them, and only the
/// sorted one is dark. There are no lines between them; one shows under the pointer, where a
/// column can be made wider.
///
/// Only the drawing is new. Sorting, resizing and moving columns are the system's.
final class QuietHeader: NSTableHeaderView {
    /// The column whose right edge is under the pointer.
    private var edge: Int? { didSet { if edge != oldValue { needsDisplay = true } } }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self && $0.userInfo?["edge"] != nil }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self, userInfo: ["edge": true]))
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        findEdge(event)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        edge = nil
    }

    /// The system follows the pointer until the button is up.
    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        if let now = window?.mouseLocationOutsideOfEventStream { findEdge(at: convert(now, from: nil)) }
    }

    private func findEdge(_ event: NSEvent) { findEdge(at: convert(event.locationInWindow, from: nil)) }

    private func findEdge(at point: NSPoint) {
        edge = bounds.contains(point) ? columns.first { abs(headerRect(ofColumn: $0).maxX - point.x) <= 5 } : nil
    }

    private var columns: [Int] {
        guard let tableView else { return [] }
        return tableView.tableColumns.indices.filter { !tableView.tableColumns[$0].isHidden }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let tableView else { return }
        let sorted = tableView.sortDescriptors.first
        for index in columns {
            var rect = headerRect(ofColumn: index)
            // The one that is being moved goes with the pointer.
            if index == draggedColumn { rect.origin.x += draggedDistance }
            guard rect.intersects(dirtyRect) else { continue }
            let column = tableView.tableColumns[index]
            let isSorted = sorted?.key != nil && sorted?.key == column.sortDescriptorPrototype?.key
            draw(column, in: rect, isFirst: index == columns.first, ascending: isSorted ? sorted?.ascending : nil)
        }
        NSColor.separatorColor.setFill()
        if let edge { NSRect(x: headerRect(ofColumn: edge).maxX - 1, y: bounds.midY - 8, width: 1, height: 16).fill() }
        NSRect(x: dirtyRect.minX, y: isFlipped ? bounds.maxY - 1 : bounds.minY, width: dirtyRect.width, height: 1).fill()
    }

    /// - Parameter ascending: nil when the table isn't sorted by this column.
    private func draw(_ column: NSTableColumn, in rect: NSRect, isFirst: Bool, ascending: Bool?) {
        // Where the values are: the first column has some extra room on the left.
        let gap = (tableView?.intercellSpacing.width ?? 0) / 2
        var room = NSRect(x: isFirst ? rect.maxX - gap - column.width : rect.minX + gap, y: rect.minY, width: column.width, height: rect.height)
        let isRight = column.headerCell.alignment == .right
        let color = ascending == nil ? NSColor.secondaryLabelColor : .labelColor
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let title = NSAttributedString(string: column.title, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: ascending == nil ? .regular : .semibold),
            .foregroundColor: color, .paragraphStyle: style
        ])
        let arrow = ascending.flatMap { Self.arrow(up: $0, color) }
        let arrowRoom = arrow.map { $0.size.width + 4 } ?? 0
        let size = title.size(), width = min(ceil(size.width), max(0, room.width - arrowRoom))
        room.origin.y = (rect.midY - size.height / 2).rounded()
        room.size.height = ceil(size.height)
        if isRight { room.origin.x = room.maxX - width }
        room.size.width = width
        title.draw(with: room, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        guard let arrow else { return }
        // Next to the title, on the side where it doesn't push the title out of line.
        arrow.draw(in: NSRect(x: isRight ? room.minX - arrowRoom : room.maxX + 4, y: (rect.midY - arrow.size.height / 2).rounded(),
                              width: arrow.size.width, height: arrow.size.height),
                   from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    private static func arrow(up: Bool, _ color: NSColor) -> NSImage? {
        NSImage(systemSymbolName: up ? "chevron.up" : "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 8, weight: .semibold).applying(.init(paletteColors: [color])))
    }
}
