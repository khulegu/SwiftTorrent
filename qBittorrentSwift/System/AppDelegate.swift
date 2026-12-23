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
        Setup.shared.isQuitting = true
        let model = Servers.shared.current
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
