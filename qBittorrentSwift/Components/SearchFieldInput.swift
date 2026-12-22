import SwiftUI
import AppKit

/// Knows when the cursor is in the toolbar's search field, and gets a few of its keys first.
/// `searchable` tells neither.
struct SearchFieldInput: NSViewRepresentable {
    enum Key { case up, down, enter, escape }

    let link: SearchFieldLink
    let focusChanged: (Bool) -> Void
    /// Returns whether the key was used.
    let take: (Key) -> Bool

    func makeNSView(context: Context) -> Listener { Listener() }
    func updateNSView(_ view: Listener, context: Context) {
        view.input = self
        link.view = view
    }

    final class Listener: NSView {
        var input: SearchFieldInput?
        private var monitor: Any?
        private var responder: NSKeyValueObservation?
        private var isInField = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            responder = nil
            guard let window else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.takes(event) == true ? nil : event
            }
            responder = window.observe(\.firstResponder) { [weak self] _, _ in
                // After the change: the field gets its editor in several steps.
                Task { @MainActor in self?.update() }
            }
        }

        private func update() {
            guard isInField != (editor != nil) else { return }
            isInField.toggle()
            input?.focusChanged(isInField)
        }

        /// The text view of the search field, while the cursor is in it. The window's other text
        /// fields are in its content, and this one is in the toolbar.
        private var editor: NSTextView? {
            guard let editor = window?.firstResponder as? NSTextView, editor.isFieldEditor,
                  let field = editor.delegate as? NSSearchField, let content = window?.contentView,
                  !field.isDescendant(of: content) || field.enclosingToolbar else { return nil }
            return editor
        }

        private func takes(_ event: NSEvent) -> Bool {
            guard event.window === window, let input, let editor, !editor.hasMarkedText(),
                  event.modifierFlags.isDisjoint(with: [.command, .shift, .option, .control]) else { return false }
            switch event.keyCode {
            case 126: return input.take(.up)
            case 125: return input.take(.down)
            case 36, 76: return input.take(.enter)
            case 53: return input.take(.escape)
            default: return false
            }
        }
    }
}

/// Lets SwiftUI move the keyboard focus from the search field to the list.
@MainActor
final class SearchFieldLink {
    fileprivate(set) weak var view: NSView?

    func goToList() {
        guard let window = view?.window else { return }
        window.makeFirstResponder(window.contentView.flatMap(Self.list))
    }

    /// The first table that isn't the sidebar is the torrent list.
    private static func list(in view: NSView) -> NSTableView? {
        if let table = view as? NSTableView, table.effectiveStyle != .sourceList { return table }
        for child in view.subviews { if let table = list(in: child) { return table } }
        return nil
    }
}

private extension NSView {
    var enclosingToolbar: Bool {
        var view: NSView? = self
        while let current = view {
            if String(describing: type(of: current)).contains("Toolbar") { return true }
            view = current.superview
        }
        return false
    }
}
