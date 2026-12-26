import AppKit

/// The chosen rows of a sidebar have a soft grey fill, as in Music, also while the sidebar has the
/// keyboard focus. AppKit makes them blue then, and has no setting for it. With one choice in every
/// section that would be a lot of blue.
///
/// Tables keep the system's selection: a blue row from edge to edge with white in it, and grey
/// while the keyboard focus is somewhere else.
@MainActor
enum SoftSelection {
    private static var isOn = false
    private static var cleared: Set<ObjectIdentifier> = []

    static func start() {
        guard !isOn else { return }
        isOn = true
        keepRowsCalm()
    }

    /// `isEmphasized` is what makes a row blue and its text white, so it stays off in a sidebar.
    private static func keepRowsCalm() {
        let selector = #selector(setter: NSTableRowView.isEmphasized)
        guard let method = class_getInstanceMethod(NSTableRowView.self, selector) else { return }
        typealias Setter = @convention(c) (NSTableRowView, Selector, Bool) -> Void
        let set = unsafeBitCast(method_getImplementation(method), to: Setter.self)
        let setInTables: @convention(block) (NSTableRowView, Bool) -> Void = { row, isEmphasized in
            let isInSidebar = MainActor.assumeIsolated {
                removeLines(from: type(of: row))
                return (row.superview as? NSTableView)?.effectiveStyle == .sourceList
            }
            set(row, selector, isEmphasized && !isInSidebar)
        }
        method_setImplementation(method, imp_implementationWithBlock(setInTables))
        keepNewRowsCalm()
    }

    /// AppKit sets `isEmphasized` of a new row before the row is in its table.
    private static func keepNewRowsCalm() {
        let selector = #selector(NSView.viewDidMoveToSuperview)
        guard let method = class_getInstanceMethod(NSTableRowView.self, selector) else { return }
        typealias Moved = @convention(c) (NSTableRowView, Selector) -> Void
        let moved = unsafeBitCast(method_getImplementation(method), to: Moved.self)
        let movedCalmly: @convention(block) (NSTableRowView) -> Void = { row in
            moved(row, selector)
            MainActor.assumeIsolated {
                if row.isEmphasized, (row.superview as? NSTableView)?.effectiveStyle == .sourceList { row.isEmphasized = false }
            }
        }
        // Not `method_setImplementation`: the method can be NSView's own, for every view there is.
        class_replaceMethod(NSTableRowView.self, selector, imp_implementationWithBlock(movedCalmly), method_getTypeEncoding(method))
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
}
