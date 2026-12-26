import AppKit
import SwiftUI

/// Marks what lies over the list, for who looks for a torrent at the place of a click.
struct ListCover: NSViewRepresentable {
    private static let covers = NSHashTable<NSView>.weakObjects()

    static func isAt(_ point: NSPoint, in window: NSWindow?) -> Bool {
        covers.allObjects.contains { $0.window === window && $0.window != nil && $0.visibleRect.contains($0.convert(point, from: nil)) }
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
