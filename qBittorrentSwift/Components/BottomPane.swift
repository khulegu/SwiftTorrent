import AppKit
import SwiftUI

/// A pane below the main one, like the debug area in Xcode. It snaps shut when its divider is dragged past
/// half of its lowest height, and comes back when the pointer does. `VSplitView` can't do that.
struct BottomPane<Main: View, Pane: View>: View {
    @Binding var isOpen: Bool
    /// Whether there is anything to show in it. Without that there is no divider to pull up either.
    let hasContent: Bool
    @ViewBuilder let main: Main
    @ViewBuilder let pane: Pane

    @AppStorage("detailPanelHeight") private var storedHeight = 300.0
    /// While the divider moves.
    @State private var draggedHeight: Double?

    static var lowest: Double { 220 }
    private static var lowestMain: Double { 160 }

    private var isShown: Bool { isOpen && hasContent }

    var body: some View {
        GeometryReader { geometry in
            let highest = max(Self.lowest, geometry.size.height - Self.lowestMain)
            let height = min(max(draggedHeight ?? storedHeight, Self.lowest), highest)
            VStack(spacing: 0) {
                main.frame(maxWidth: .infinity, maxHeight: .infinity)
                Rectangle()
                    .fill(Color(nsColor: .separatorColor))
                    .frame(height: isShown ? 1 : 0)
                    .overlay(alignment: isShown ? .center : .bottom) {
                        if hasContent {
                            DividerHandle(height: isShown ? height : 0, highest: highest) { move(to: $0) } finish: { finish() }
                                .frame(height: 9)
                        }
                    }
                    .zIndex(1)
                if isShown { pane.frame(height: height) }
            }
        }
        .frame(minHeight: Self.lowestMain + (isShown ? Self.lowest + 1 : 0))
    }

    private func move(to height: Double) {
        let opens = height >= Self.lowest / 2
        if opens { draggedHeight = height }
        if opens != isOpen { isOpen = opens }
    }

    /// A pane that was dragged shut opens again as high as it was before.
    private func finish() {
        if isOpen, let draggedHeight { storedHeight = max(draggedHeight, Self.lowest) }
        draggedHeight = nil
    }
}

/// Wider than the line, so that it is easy to grab.
private struct DividerHandle: NSViewRepresentable {
    /// 0 when the pane is hidden.
    let height: Double
    let highest: Double
    let move: (Double) -> Void
    let finish: () -> Void

    func makeNSView(context: Context) -> Handle { Handle() }

    func updateNSView(_ view: Handle, context: Context) {
        view.height = height
        view.highest = highest
        view.move = move
        view.finish = finish
    }

    final class Handle: NSView {
        var height = 0.0, highest = 0.0
        var move: (Double) -> Void = { _ in }
        var finish: () -> Void = {}
        private var start: (pointer: Double, height: Double)?

        override init(frame: NSRect) {
            super.init(frame: frame)
            setAccessibilityElement(true)
            setAccessibilityRole(.splitter)
            setAccessibilityLabel("Height of the details")
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeUpDown) }

        override func mouseDown(with event: NSEvent) { start = (event.locationInWindow.y, height) }

        override func mouseDragged(with event: NSEvent) {
            guard let start else { return }
            move(min(start.height + event.locationInWindow.y - start.pointer, highest))
        }

        override func mouseUp(with event: NSEvent) {
            start = nil
            finish()
        }

        override func accessibilityValue() -> Any? { height }
        override func accessibilityPerformIncrement() -> Bool { step(40) }
        override func accessibilityPerformDecrement() -> Bool { step(-40) }

        private func step(_ change: Double) -> Bool {
            // From the lowest height one step down hides it, and one step up brings it back.
            let target = height + change
            move(height == 0 && change > 0 ? BottomPane<EmptyView, EmptyView>.lowest : target < BottomPane<EmptyView, EmptyView>.lowest ? 0 : min(target, highest))
            finish()
            return true
        }
    }
}
