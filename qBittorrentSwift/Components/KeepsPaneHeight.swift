import SwiftUI

extension View {
    /// Opens the bottom pane of a `VSplitView` as high as it was left. The split view shares the
    /// room anew each time a pane is added, and doesn't look at an ideal height.
    func keepsPaneHeight(_ key: String, initial: Double) -> some View {
        background(PaneHeight(key: key, initial: initial))
    }
}

private struct PaneHeight: NSViewRepresentable {
    let key: String
    let initial: Double

    func makeNSView(context: Context) -> Keeper { Keeper(key: key, initial: initial) }
    func updateNSView(_ view: Keeper, context: Context) {}

    final class Keeper: NSView {
        private let key: String
        private let initial: Double
        private var isRestored = false

        init(key: String, initial: Double) {
            self.key = key
            self.initial = initial
            super.init(frame: .zero)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            guard window != nil, bounds.height > 0 else { return }
            if isRestored {
                UserDefaults.standard.set(bounds.height, forKey: key)
            } else if let split = splitView, split.arrangedSubviews.count > 1, split.bounds.height > 0 {
                isRestored = true
                let height = UserDefaults.standard.object(forKey: key) as? Double ?? initial
                split.setPosition(split.bounds.height - height - split.dividerThickness, ofDividerAt: split.arrangedSubviews.count - 2)
            }
        }

        private var splitView: NSSplitView? {
            var view = superview
            while let current = view {
                if let split = current as? NSSplitView, !split.isVertical { return split }
                view = current.superview
            }
            return nil
        }
    }
}
