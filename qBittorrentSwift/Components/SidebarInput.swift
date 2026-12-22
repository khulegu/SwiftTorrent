import SwiftUI

/// Takes the clicks and arrow keys of a sidebar where every section has its own choice. A list
/// knows only one selection: on a click it lets go of all other rows until the mouse button is up,
/// so the other sections would flicker. This way the list only gets to see the result.
///
/// Rows are counted from the top, without the section titles. Everything else, and every case that
/// doesn't fit, goes to the list as always.
struct SidebarInput: NSViewRepresentable {
    /// How many rows there are, to be sure that this and the list count the same ones.
    let count: Int
    let choose: (_ row: Int, _ isCommandClick: Bool) -> Void
    /// Returns the row to scroll to.
    let move: (_ step: Int) -> Int?

    func makeNSView(context: Context) -> Listener { Listener() }
    func updateNSView(_ view: Listener, context: Context) { view.input = self }

    final class Listener: NSView {
        var input: SidebarInput?
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = window == nil ? nil : NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { [weak self] event in
                self?.takes(event) == true ? nil : event
            }
        }

        private func takes(_ event: NSEvent) -> Bool {
            // The click that brings the window to the front is only for that.
            guard let window, event.window === window, window.isKeyWindow, let input else { return false }
            return event.type == .keyDown ? takesKey(event, window, input) : takesClick(event, window, input)
        }

        private func takesClick(_ event: NSEvent, _ window: NSWindow, _ input: SidebarInput) -> Bool {
            guard !event.modifierFlags.contains(.control), let content = window.contentView,
                  let list = Self.sidebar(content.hitTest(content.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow)) else { return false }
            let row = list.row(at: list.convert(event.locationInWindow, from: nil))
            // Below the last row: the choices stay.
            guard row >= 0 else { window.makeFirstResponder(list); return true }
            let rows = rows(of: list)
            guard rows.count == input.count, let index = rows.firstIndex(of: row) else { return false }
            window.makeFirstResponder(list)
            input.choose(index, event.modifierFlags.contains(.command))
            return true
        }

        private func takesKey(_ event: NSEvent, _ window: NSWindow, _ input: SidebarInput) -> Bool {
            guard let key = event.specialKey, key == .upArrow || key == .downArrow,
                  event.modifierFlags.isDisjoint(with: [.command, .shift, .option, .control]),
                  let list = window.firstResponder as? NSOutlineView, Self.sidebar(list) != nil else { return false }
            let rows = rows(of: list)
            guard rows.count == input.count else { return false }
            if let index = input.move(key == .upArrow ? -1 : 1), rows.indices.contains(index) { list.scrollRowToVisible(rows[index]) }
            return true
        }

        /// The section titles are on level 0.
        private func rows(of list: NSOutlineView) -> [Int] { (0..<list.numberOfRows).filter { list.level(forRow: $0) > 0 } }

        private static func sidebar(_ view: NSView?) -> NSOutlineView? {
            var view = view
            while let current = view {
                if let list = current as? NSOutlineView { return list.effectiveStyle == .sourceList && list.allowsMultipleSelection ? list : nil }
                view = current.superview
            }
            return nil
        }
    }
}
