import AppKit
import SwiftUI

/// What you can do with several selected torrents, close to them. It comes with the second one, and
/// gives its place to the "Removed" message.
struct SelectionBar: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let summary = model.selectionSummary
        let isShown = summary.ids.count > 1 && model.removal == nil
        content
            // Not an overlay: then the last torrent could never be scrolled out from under it.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isShown {
                    ViewThatFits(in: .horizontal) {
                        SelectionActions(model: model, summary: summary, showsNames: true)
                        SelectionActions(model: model, summary: summary, showsNames: false)
                    }
                    .padding(12)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.2), value: isShown)
    }
}

private struct SelectionActions: View {
    let model: AppModel
    let summary: SelectionSummary
    let showsNames: Bool

    var body: some View {
        HStack(spacing: 2) {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(summary.ids.count) selected").fontWeight(.semibold)
                if summary.size > 0 { Text(Format.size(summary.size)).font(.caption).foregroundStyle(.secondary) }
            }
            .monospacedDigit()
            .fixedSize()
            .accessibilityElement(children: .combine)
            separator
            if summary.canStart { action("Start", "play") { model.start(summary.ids) } }
            if summary.canStop { action("Stop", "stop") { model.stop(summary.ids) } }
            CategoryMenu(model: model, summary: summary)
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Category")
            action("Move To…", Symbols.moveToFolder) { if let id = summary.primary { model.chooseLocation(summary.ids, primary: id) } }
            separator
            action("Remove…", "trash") { model.requestRemoval(summary.ids) }.foregroundStyle(QB.error)
            Button("Select None", systemImage: "xmark") { model.selection = [] }
                .labelStyle(.iconOnly)
                .foregroundStyle(.secondary)
                .help("Select none")
        }
        .buttonStyle(CapsuleActionStyle())
        .labelStyle(BarLabel(showsTitle: showsNames))
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .frame(height: 42)
        .background(ListCover())
        // A click between the buttons isn't for the torrent behind them.
        .contentShape(.capsule)
        .onTapGesture {}
        .modifier(FloatingCapsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Actions for \(summary.ids.count) selected torrents")
    }

    private var separator: some View { Divider().frame(height: 18).padding(.horizontal, 6) }

    private func action(_ title: String, _ symbol: String, _ run: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: run).help(title)
    }
}

private struct BarLabel: LabelStyle {
    let showsTitle: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon
            if showsTitle { configuration.title.lineLimit(1) }
        }
    }
}

/// Plain until the pointer is on it, like in the toolbar.
private struct CapsuleActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

    private struct Face: View {
        let configuration: Configuration
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .padding(.horizontal, 10)
                .frame(minWidth: 30, minHeight: 30)
                .background(.primary.opacity(configuration.isPressed ? 0.16 : isHovered ? 0.08 : 0), in: .capsule)
                .contentShape(.capsule)
                .onHover { isHovered = $0 }
        }
    }
}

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
