import AppKit

/// A right click selects the row under it before its menu opens, as in Finder. Rows that are
/// selected already stay so, all of them.
///
/// AppKit alone only draws a border around the row, and has no setting against it. So the method
/// that draws it is replaced, and skips selected rows. If Apple renames or changes that method,
/// the border comes back and nothing else changes.
@MainActor
enum RightClickSelection {
    private static var monitor: Any?

    static func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { event in
            if event.type == .rightMouseDown || event.modifierFlags.contains(.control) { select(at: event) }
            return event
        }
        leaveOutBorder()
    }

    private static func leaveOutBorder() {
        let selector = NSSelectorFromString("drawContextMenuHighlightForRow:")
        guard let method = class_getInstanceMethod(NSTableView.self, selector),
              // Returns nothing and takes one row number.
              let types = method_getTypeEncoding(method), String(cString: types) == "v24@0:8q16" else { return }
        typealias Draw = @convention(c) (NSTableView, Selector, Int) -> Void
        let draw = unsafeBitCast(method_getImplementation(method), to: Draw.self)
        let drawUnlessSelected: @convention(block) (NSTableView, Int) -> Void = { table, row in
            // Without a selected row, as in the sidebar, the border is all that shows what the menu is for.
            let selected = MainActor.assumeIsolated { table.selectedRowIndexes.contains(row) }
            if !selected { draw(table, selector, row) }
        }
        method_setImplementation(method, imp_implementationWithBlock(drawUnlessSelected))
    }

    static func select(at event: NSEvent) {
        // Behind an open dialog the window takes no clicks.
        guard let window = event.window, window.attachedSheet == nil, let table = table(under: event),
              // In a sidebar, a selection changes what the window shows.
              table.effectiveStyle != .sourceList else { return }
        let row = table.row(at: table.convert(event.locationInWindow, from: nil))
        guard row >= 0, !table.selectedRowIndexes.contains(row),
              // The title of a group isn't a torrent.
              table.rowView(atRow: row, makeIfNecessary: false)?.isGroupRowStyle != true else { return }
        window.makeFirstResponder(table)
        table.selectRowIndexes([row], byExtendingSelection: false)
    }

    static func table(under event: NSEvent) -> NSTableView? {
        guard let content = event.window?.contentView else { return nil }
        var view = content.hitTest(content.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow)
        while let current = view {
            if let table = current as? NSTableView { return table }
            view = current.superview
        }
        return nil
    }
}
