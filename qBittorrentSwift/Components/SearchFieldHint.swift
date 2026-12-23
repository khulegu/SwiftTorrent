import SwiftUI
import AppKit

/// Shows ⌘F at the end of the toolbar's search field while it is empty and not in use.
/// `searchable` has only a prompt, which is at the start.
struct SearchFieldHint: NSViewRepresentable {
    let isEmpty: Bool

    func makeNSView(context: Context) -> Finder { Finder() }
    func updateNSView(_ view: Finder, context: Context) {
        view.isEmpty = isEmpty
        view.update()
    }

    final class Finder: NSView {
        var isEmpty = true
        private let hint = Hint(labelWithString: "⌘F")

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            hint.removeFromSuperview()
            guard let window else { return }
            // After every event: the toolbar makes its field later, and again when the window gets wide enough for it.
            NotificationCenter.default.addObserver(self, selector: #selector(update), name: NSWindow.didUpdateNotification, object: window)
        }

        @objc func update() {
            guard let field = window?.toolbar?.items.lazy.compactMap({ $0 as? NSSearchToolbarItem }).first?.searchField else { return }
            if hint.superview !== field { put(in: field) }
            let isHidden = !isEmpty || !field.stringValue.isEmpty || field.currentEditor() != nil
            if hint.isHidden != isHidden { hint.isHidden = isHidden }
        }

        private func put(in field: NSSearchField) {
            hint.removeFromSuperview()
            hint.font = .systemFont(ofSize: 11)
            hint.textColor = .secondaryLabelColor
            hint.setAccessibilityElement(false)
            hint.translatesAutoresizingMaskIntoConstraints = false
            field.addSubview(hint)
            NSLayoutConstraint.activate([
                hint.trailingAnchor.constraint(equalTo: field.trailingAnchor, constant: -10),
                hint.centerYAnchor.constraint(equalTo: field.centerYAnchor)
            ])
        }
    }

    /// A click on it goes to the field.
    private final class Hint: NSTextField {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
