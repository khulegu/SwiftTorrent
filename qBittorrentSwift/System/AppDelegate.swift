import AppKit

/// The few things SwiftUI has no scene or modifier for.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        Appearance.applyStored()   // before the first window shows, or it flashes in the other colours
        SiriMenuItem.keepOut()
        RightClickSelection.start()
        SoftSelection.start()
        ColumnAutoFit.start()
    }

    func applicationDidFinishLaunching(_ notification: Notification) { Updates.shared.start() }

    /// Of several files opened at once, SwiftUI gives the first to `onOpenURL` and the rest only to this.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard !urls.isEmpty else { return }
        if Setup.shared.isNeeded { urls.forEach(Setup.shared.open) } else { Servers.shared.current.openTogether(urls) }
    }

    /// Transfers go on without a window, so closing it must not quit.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// A removal that could still be undone becomes final, also when a server has to hear of it first.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let model = Servers.shared.current
        if model.waitingCount > 0, !confirmsQuit(model) { return .terminateCancel }
        Setup.shared.isQuitting = true
        guard model.removal != nil else { return .terminateNow }
        model.finishRemoval()
        guard let remote = model.remote else { return .terminateNow }   // the engine finishes its own work
        let answer = Task { @MainActor in
            await remote.finishCommands()
            guard !Task.isCancelled else { return }
            sender.reply(toApplicationShouldTerminate: true)
        }
        Task { @MainActor in
            // A server that doesn't answer can't keep the app open.
            try? await Task.sleep(for: .seconds(4))
            answer.cancel()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    /// Torrents that wait for a server are only in memory.
    private func confirmsQuit(_ model: AppModel) -> Bool {
        let alert = NSAlert(), count = model.waitingCount
        alert.messageText = "\(count == 1 ? "1 torrent still waits" : "\(count) torrents still wait") for \u{201C}\(model.remote?.server.displayName ?? "")\u{201D}"
        alert.informativeText = "The server hasn\u{2019}t answered yet. If you quit now, \(count == 1 ? "it isn\u{2019}t" : "they aren\u{2019}t") added."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle: "Start All", action: #selector(startAll), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Stop All", action: #selector(stopAll), keyEquivalent: "").target = self
        menu.addItem(.separator())
        let turtle = menu.addItem(withTitle: "Alternative Speed Limits", action: #selector(toggleTurtle), keyEquivalent: "")
        turtle.target = self
        turtle.state = AppModel.shared.alternativeSpeedLimits ? .on : .off
        return menu
    }

    @objc private func startAll() { AppModel.shared.startAll() }
    @objc private func stopAll() { AppModel.shared.stopAll() }
    @objc private func toggleTurtle() { AppModel.shared.alternativeSpeedLimits.toggle() }
}
