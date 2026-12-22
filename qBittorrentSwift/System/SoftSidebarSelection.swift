import AppKit

/// The chosen rows of a sidebar have a soft grey fill, as in Music, also while the sidebar has the
/// keyboard focus. AppKit then makes them blue, and with one choice in every section that is a lot
/// of blue. There is no setting for it, so the setter of `isEmphasized` leaves sidebars out.
@MainActor
enum SoftSidebarSelection {
    private static var isOn = false

    static func start() {
        let selector = #selector(setter: NSTableRowView.isEmphasized)
        guard !isOn, let method = class_getInstanceMethod(NSTableRowView.self, selector) else { return }
        isOn = true
        typealias Setter = @convention(c) (NSTableRowView, Selector, Bool) -> Void
        let set = unsafeBitCast(method_getImplementation(method), to: Setter.self)
        let setOutsideSidebars: @convention(block) (NSTableRowView, Bool) -> Void = { row, isEmphasized in
            let isInSidebar = MainActor.assumeIsolated { (row.superview as? NSTableView)?.effectiveStyle == .sourceList }
            set(row, selector, isEmphasized && !isInSidebar)
        }
        method_setImplementation(method, imp_implementationWithBlock(setOutsideSidebars))

        // A row that scrolls into view can be set before it is in its table, so it is set again there.
        let moved = #selector(NSView.viewDidMoveToSuperview)
        guard let inherited = class_getInstanceMethod(NSTableRowView.self, moved) else { return }
        typealias Moved = @convention(c) (NSTableRowView, Selector) -> Void
        let didMove = unsafeBitCast(method_getImplementation(inherited), to: Moved.self)
        let setAgain: @convention(block) (NSTableRowView) -> Void = { row in
            didMove(row, moved)
            MainActor.assumeIsolated { if row.isEmphasized { row.isEmphasized = true } }
        }
        class_replaceMethod(NSTableRowView.self, moved, imp_implementationWithBlock(setAgain), method_getTypeEncoding(inherited))
    }
}
