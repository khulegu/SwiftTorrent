import AppKit
import SwiftUI

/// At the top of the sidebar: whose torrents these are. A click or ⌘K opens the menu to switch.
struct ServerPicker: View {
    @Environment(Servers.self) private var servers
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: model.isRemote ? servers.currentServer?.symbol ?? "server.rack" : "laptopcomputer").foregroundStyle(.secondary).frame(width: 18)
            Text(name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            if model.isRemote { Circle().fill(tint).frame(width: 7, height: 7) }
            Text("⌘K").font(.caption).foregroundStyle(.secondary).fixedSize()
            Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 7))
        .accessibilityHidden(true)
        .overlay {
            ServerMenuButton(servers: servers, name: name, status: model.isRemote ? status : nil, isWanted: servers.isSwitching) {
                SettingsNavigator.shared.open(.servers)
                openSettings()
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
    }

    private var name: String { model.remote?.server.displayName ?? "This Mac" }

    private var tint: Color {
        switch model.connection {
        case .connected: QB.downloading
        case .connecting: QB.lock
        case .failed: QB.error
        }
    }

    private var status: String {
        switch model.connection {
        case .connected: "Connected, qBittorrent \(model.remote?.version ?? "")"
        case .connecting: "Connecting…"
        case .failed(let error): "Not connected. \(error.localizedDescription)"
        }
    }
}

/// The part of the picker that takes the click. SwiftUI's own menu can't be opened by a key.
private struct ServerMenuButton: NSViewRepresentable {
    let servers: Servers
    let name: String
    /// How the server is doing; nil on this Mac.
    let status: String?
    /// ⌘K was pressed.
    let isWanted: Bool
    let manage: () -> Void

    func makeNSView(context: Context) -> Button { Button() }

    func updateNSView(_ view: Button, context: Context) {
        view.servers = servers
        view.manage = manage
        view.toolTip = status ?? "The torrents on this Mac. Click to control a qBittorrent on another computer."
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.popUpButton)
        view.setAccessibilityLabel("Server")
        view.setAccessibilityValue([name, status].compactMap { $0 }.joined(separator: ", "))
        if isWanted { view.openSoon() }
    }

    final class Button: NSView {
        var servers: Servers?
        var manage: () -> Void = {}

        override func mouseDown(with event: NSEvent) { open() }
        override func accessibilityPerformPress() -> Bool { openFromLoop(); return true }

        // For those who use the keyboard for all controls.
        override var acceptsFirstResponder: Bool { NSApp.isFullKeyboardAccessEnabled }
        override var focusRingMaskBounds: NSRect { bounds }
        override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill() }
        override func keyDown(with event: NSEvent) {
            if event.charactersIgnoringModifiers == " " { open() } else { super.keyDown(with: event) }
        }

        /// ⌘K can open the window too, and then this comes before the window is there.
        func openSoon(tries: Int = 20) {
            DispatchQueue.main.async { [weak self] in
                guard let self, let servers, servers.isSwitching else { return }
                if let window, window.isVisible {
                    servers.isSwitching = false
                    if window.attachedSheet == nil { openFromLoop() }
                } else if tries > 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.openSoon(tries: tries - 1) }
                } else {
                    servers.isSwitching = false
                }
            }
        }

        /// Not in a block of the main queue: the queue waits for it until the menu closes, and the speeds
        /// and progress with it.
        private func openFromLoop() {
            RunLoop.main.perform(inModes: [.default]) { [weak self] in MainActor.assumeIsolated { self?.open() } }
        }

        private func open() {
            guard let servers, let window, let content = window.contentView else { return }
            let menu = menu(servers)
            // With the sidebar hidden, the menu opens where the picker would be.
            if visibleRect.width > 40 {
                menu.minimumWidth = bounds.width
                menu.popUp(positioning: nil, at: NSPoint(x: 0, y: isFlipped ? bounds.maxY + 5 : -5), in: self)
            } else {
                let top = content.convert(NSPoint(x: 10, y: window.contentLayoutRect.maxY - 5), from: nil)
                menu.minimumWidth = 210
                menu.popUp(positioning: nil, at: top, in: content)
            }
        }

        private func menu(_ servers: Servers) -> NSMenu {
            let menu = NSMenu()
            let shown = servers.currentServer?.id
            func choice(_ title: String, _ symbol: String, _ server: RemoteServer?) {
                let number = menu.items.count + 1
                let item = MenuItem(title, symbol, key: number <= 9 ? "\(number)" : "") { if servers.currentServer?.id != server?.id { servers.show(server) } }
                item.state = shown == server?.id ? .on : .off
                menu.addItem(item)
            }
            choice("This Mac", "laptopcomputer", nil)
            for server in servers.list { choice(server.displayName, server.symbol, server) }
            menu.addItem(.separator())
            menu.addItem(MenuItem("Add Server…", "plus") { servers.add() })
            if !servers.list.isEmpty { menu.addItem(MenuItem("Manage Servers…", "slider.horizontal.3", run: manage)) }
            if let address = servers.currentServer?.url { menu.addItem(MenuItem("Open Web Page", "globe") { NSWorkspace.shared.open(address) }) }
            return menu
        }
    }

    private final class MenuItem: NSMenuItem {
        private let run: () -> Void

        init(_ title: String, _ symbol: String, key: String = "", run: @escaping () -> Void) {
            self.run = run
            super.init(title: title, action: #selector(choose), keyEquivalent: key)
            target = self
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            // Or macOS 27 leaves the icons out.
            if #available(macOS 27, *) { preferredImageVisibility = .visible }
        }

        required init(coder: NSCoder) { fatalError("Not from a file") }

        @objc private func choose() { run() }
    }
}

#Preview {
    let model = AppModel()
    ServerPicker().environment(model).environment(Servers(local: model)).frame(width: 230).padding(.vertical)
}
