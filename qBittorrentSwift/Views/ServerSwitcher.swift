import SwiftUI

/// ⌘K: this Mac and the servers in a small panel over the main window. Type a part of a name, or use
/// the arrow keys, and press Return.
struct ServerSwitcher: View {
    let servers: Servers
    @State private var text = ""
    @State private var marked = 0
    @FocusState private var isTyping: Bool
    /// A pointer that only rests where the panel appears must not mark a row.
    @State private var pointer: CGPoint?
    private let checks = ServerChecks.shared

    private enum Place: Hashable { case thisMac, server(RemoteServer.ID), add }

    /// nil is this Mac.
    private struct Row: Identifiable {
        var place: Place, server: RemoteServer?, title: String, number: Int?
        var id: Place { place }
    }

    private var rows: [Row] {
        let words = text.trimmingCharacters(in: .whitespaces)
        var rows = [Row(place: .thisMac, server: nil, title: "This Mac", number: 1)]
        rows += servers.list.enumerated().map { Row(place: .server($1.id), server: $1, title: $1.displayName, number: $0 + 2) }
        if !words.isEmpty { rows.removeAll { !$0.title.localizedStandardContains(words) && $0.server?.address.localizedStandardContains(words) != true } }
        return rows + [Row(place: .add, server: nil, title: "Add Server…", number: nil)]
    }

    var body: some View {
        let rows = rows
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Switch server", text: $text, prompt: Text("Switch to…"))
                    .textFieldStyle(.plain)
                    .focused($isTyping)
                    .onSubmit { choose(marked) }
                    .onKeyPress(.downArrow) { move(1) }
                    .onKeyPress(.upArrow) { move(-1) }
            }
            .font(.title3)
            .padding(.horizontal, 16)
            .frame(height: 46)
            Divider()
            ScrollView {
                VStack(spacing: 1) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        Button { choose(index) } label: { label(row, isMarked: index == marked) }
                            .buttonStyle(.plain)
                            .onContinuousHover(coordinateSpace: .global) { phase in
                                guard case .active(let place) = phase else { return }
                                if let pointer, pointer != place { marked = index }
                                pointer = place
                            }
                    }
                }
                .padding(6)
            }
            .frame(height: min(CGFloat(rows.count) * 45 + 12, 330))
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(width: 440)
        // Or the progress bars shine through, and the names are hard to read.
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.75), in: .rect(cornerRadius: 16))
        .modifier(FloatingPanel())
        .onExitCommand(perform: close)
        .onAppear {
            isTyping = true
            // Return goes to the first other one, so with two it is back and forth.
            marked = rows.firstIndex { $0.place != .add && $0.server?.id != servers.currentServer?.id } ?? 0
            servers.list.filter { $0.id != servers.currentServer?.id }.forEach(checks.checkIfNeeded)
        }
        .onChange(of: text) { marked = 0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Switch Server")
        .accessibilityAddTraits(.isModal)
    }

    private func label(_ row: Row, isMarked: Bool) -> some View {
        let isShown = row.place != .add && row.server?.id == servers.currentServer?.id
        return HStack(spacing: 11) {
            Image(systemName: row.place == .add ? "plus" : row.server?.symbol ?? "laptopcomputer").font(.title3).foregroundStyle(.secondary).frame(width: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.title).fontWeight(isShown ? .semibold : .regular).lineLimit(1).truncationMode(.middle)
                if let server = row.server {
                    ServerStatus(result: servers.result(server), kind: server.kind, isShort: true) { Text(server.address) }
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if isShown { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint).accessibilityLabel("In the window") }
            if let number = row.number, number <= 9 { Text("⌘\(number)").foregroundStyle(.secondary).monospacedDigit() }
        }
        .padding(.horizontal, 10)
        .frame(height: 44)
        .background(isMarked ? AnyShapeStyle(.primary.opacity(0.09)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 9))
        .contentShape(.rect)
        .accessibilityAddTraits(isMarked ? .isSelected : [])
    }

    private func move(_ step: Int) -> KeyPress.Result {
        marked = (marked + step + rows.count) % rows.count
        return .handled
    }

    private func choose(_ index: Int) {
        guard rows.indices.contains(index) else { return }
        let row = rows[index]
        close()
        if row.place == .add { servers.add() } else if row.server?.id != servers.currentServer?.id { servers.show(row.server) }
    }

    private func close() { servers.isSwitching = false }
}

/// Puts the switcher over the window. A click beside it closes it.
struct ServerSwitching: ViewModifier {
    let servers: Servers

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if servers.isSwitching {
                ZStack(alignment: .top) {
                    Color.black.opacity(0.12).ignoresSafeArea().contentShape(.rect).onTapGesture { servers.isSwitching = false }.accessibilityHidden(true)
                    ServerSwitcher(servers: servers).padding(.top, 70)
                }
            }
        }
    }
}

#Preview {
    let servers = Servers(local: AppModel())
    ServerSwitcher(servers: servers).padding(40)
}
