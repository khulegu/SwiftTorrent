import AppKit

/// A right click selects the row under it before its menu opens, as in Finder. AppKit alone only
/// draws a border around the row. Rows that are selected already stay so, all of them.
@MainActor
enum RightClickSelection {
    private static var monitor: Any?

    static func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { event in
            if event.type == .rightMouseDown || event.modifierFlags.contains(.control) { select(at: event) }
            return event
        }
    }

    static func select(at event: NSEvent) {
        guard let window = event.window, let content = window.contentView,
              let table = table(under: content.hitTest(content.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow)),
              // In a sidebar, a selection changes what the window shows.
              table.effectiveStyle != .sourceList else { return }
        let row = table.row(at: table.convert(event.locationInWindow, from: nil))
        guard row >= 0, !table.selectedRowIndexes.contains(row) else { return }
        window.makeFirstResponder(table)
        table.selectRowIndexes([row], byExtendingSelection: false)
    }

    private static func table(under view: NSView?) -> NSTableView? {
        var view = view
        while let current = view {
            if let table = current as? NSTableView { return table }
            view = current.superview
        }
        return nil
    }
}
