import AppKit

/// Chosen rows have a soft fill, as in Music, and what is in them keeps its own colours.
/// AppKit fills a row with strong blue and turns its text white, and has no setting for it.
///
/// - In a sidebar the fill is grey, also while the sidebar has the keyboard focus. With one choice
///   in every section, blue would be a lot of blue.
/// - In a table it is a light blue, and grey while the keyboard focus is somewhere else.
@MainActor
enum SoftSelection {
    private static var isOn = false
    private static var cleared: Set<ObjectIdentifier> = []

    static func start() {
        guard !isOn else { return }
        isOn = true
        keepRowsCalm()
        drawRowsSoft()
    }

    /// `isEmphasized` is what makes a row blue and its text white, so it stays off.
    private static func keepRowsCalm() {
        let selector = #selector(setter: NSTableRowView.isEmphasized)
        guard let method = class_getInstanceMethod(NSTableRowView.self, selector) else { return }
        typealias Setter = @convention(c) (NSTableRowView, Selector, Bool) -> Void
        let set = unsafeBitCast(method_getImplementation(method), to: Setter.self)
        let setNever: @convention(block) (NSTableRowView, Bool) -> Void = { row, _ in
            set(row, selector, false)
            // Called when the keyboard focus comes or goes, which changes the fill below.
            MainActor.assumeIsolated {
                removeLines(from: type(of: row))
                row.needsDisplay = true
            }
        }
        method_setImplementation(method, imp_implementationWithBlock(setNever))
    }

    private static func drawRowsSoft() {
        let selector = #selector(NSTableRowView.drawSelection(in:))
        guard let method = class_getInstanceMethod(NSTableRowView.self, selector) else { return }
        typealias Draw = @convention(c) (NSTableRowView, Selector, NSRect) -> Void
        let draw = unsafeBitCast(method_getImplementation(method), to: Draw.self)
        let drawSoft: @convention(block) (NSTableRowView, NSRect) -> Void = { row, rect in
            let isDrawn = MainActor.assumeIsolated { drawSelection(of: row) }
            if !isDrawn { draw(row, selector, rect) }
        }
        method_setImplementation(method, imp_implementationWithBlock(drawSoft))
    }

    /// SwiftUI draws a line under every row of a table without stripes, and its setting for lists does
    /// nothing here. The one under the title of a group stays.
    private static func removeLines(from rowClass: AnyClass) {
        guard rowClass != NSTableRowView.self, cleared.insert(ObjectIdentifier(rowClass)).inserted else { return }
        let selector = #selector(NSTableRowView.drawSeparator(in:))
        guard let method = class_getInstanceMethod(rowClass, selector) else { return }
        typealias Draw = @convention(c) (NSTableRowView, Selector, NSRect) -> Void
        let draw = unsafeBitCast(method_getImplementation(method), to: Draw.self)
        let drawTitlesOnly: @convention(block) (NSTableRowView, NSRect) -> Void = { row, rect in
            let isRow = MainActor.assumeIsolated { !row.isGroupRowStyle && (row.superview as? NSTableView)?.style == .fullWidth }
            if !isRow { draw(row, selector, rect) }
        }
        class_replaceMethod(rowClass, selector, imp_implementationWithBlock(drawTitlesOnly), method_getTypeEncoding(method))
    }

    private static func drawSelection(of row: NSTableRowView) -> Bool {
        guard let table = row.superview as? NSTableView, table.effectiveStyle != .sourceList,
              row.isSelected, row.selectionHighlightStyle != .none else { return false }
        let hasFocus = row.window?.isKeyWindow == true && (row.window?.firstResponder as? NSView)?.isDescendant(of: table) == true
        (hasFocus ? NSColor.controlAccentColor.withAlphaComponent(0.24) : .unemphasizedSelectedContentBackgroundColor).setFill()
        var shape = row.bounds.insetBy(dx: table.effectiveStyle == .inset ? 10 : 5, dy: 0)
        // Rows next to each other become one shape: what sticks out here is cut off by the row.
        let radius: CGFloat = 6
        if row.isPreviousRowSelected { shape.origin.y -= radius; shape.size.height += radius }
        if row.isNextRowSelected { shape.size.height += radius }
        NSGraphicsContext.saveGraphicsState()
        row.bounds.clip()
        NSBezierPath(roundedRect: shape, xRadius: radius, yRadius: radius).fill()
        NSGraphicsContext.restoreGraphicsState()
        return true
    }
}
