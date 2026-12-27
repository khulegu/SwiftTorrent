import AppKit
import SwiftUI

/// Marks what lies over the list, for who looks for a torrent at the place of a click.
struct ListCover: NSViewRepresentable {
    private static let covers = NSHashTable<NSView>.weakObjects()

    static func isAt(_ point: NSPoint, in window: NSWindow?) -> Bool {
        covers.allObjects.contains { $0.window === window && $0.window != nil && $0.shows(point) }
    }

    func makeNSView(context: Context) -> NSView {
        let view = Cover()
        Self.covers.add(view)
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Cover: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

extension NSView {
    /// Whether this view is at a point of its window, and not scrolled away there. The visible part alone
    /// isn't enough: a view that doesn't clip can say that it is larger than the view.
    func shows(_ pointInWindow: NSPoint) -> Bool { bounds.intersection(visibleRect).contains(convert(pointInWindow, from: nil)) }
}
