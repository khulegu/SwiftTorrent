import AppKit
import UniformTypeIdentifiers
import UserNotifications

extension UTType {
    /// Declared in Info.plist.
    static let torrent = UTType(importedAs: "org.bittorrent.torrent")
}

/// Turns the state of the session into the things macOS shows or does outside the window: the
/// speeds on the Dock icon, the "finished" notification, and staying awake during transfers.
@MainActor
final class SystemIntegration {
    private var activity: (options: ProcessInfo.ActivityOptions, token: NSObjectProtocol)?
    private let dock = DockSpeeds()
    private let notifications = FinishedNotifications()

    func update(torrents: [Torrent], stats: SessionStats) {
        stayAwake(torrents)
        dock.show(download: TorrentSettings.showDockSpeeds ? stats.downloadSpeed : 0,
                  upload: TorrentSettings.showDockSpeeds ? stats.uploadSpeed : 0)
    }

    /// Asking for permission makes sense to people right after they add something.
    func torrentAdded() {
        if TorrentSettings.notifyOnCompletion { notifications.requestPermission() }
    }

    func torrentFinished(_ torrent: Torrent, on server: String? = nil) {
        if TorrentSettings.notifyOnCompletion { notifications.post(torrent, server) }
    }

    /// Without an activity, App Nap slows the app down as soon as its window is hidden.
    private func stayAwake(_ torrents: [Torrent]) {
        let isDownloading = torrents.contains { $0.state == .downloading || $0.state == .downloadingMetadata }
        let isSeeding = torrents.contains { $0.state == .uploading }
        let running = torrents.contains { !$0.state.isPaused }
        let blockSleep = (isDownloading && TorrentSettings.preventSleepDownloading)
            || (isSeeding && TorrentSettings.preventSleepSeeding)

        let wanted: ProcessInfo.ActivityOptions? = blockSleep ? .userInitiated
            : running ? .userInitiatedAllowingIdleSystemSleep : nil
        guard wanted != activity?.options else { return }
        if let activity { ProcessInfo.processInfo.endActivity(activity.token) }
        activity = wanted.map { ($0, ProcessInfo.processInfo.beginActivity(options: $0, reason: "Transferring torrents")) }
    }
}

// MARK: - Dock

/// Draws the transfer speeds over the app's Dock icon, like qBittorrent does on the Mac.
@MainActor
private final class DockSpeeds {
    private var shown = ""

    func show(download: Int64, upload: Int64) {
        guard let app = NSApp else { return }   // not there yet while the app is starting
        let label = DockTileView.label(download: download, upload: upload)
        guard label != shown else { return }
        shown = label
        if label.isEmpty {
            app.dockTile.contentView = nil
        } else {
            let view = DockTileView()
            view.label = label
            app.dockTile.contentView = view
        }
        app.dockTile.display()
    }
}

/// The app icon with the speeds in one small label. Settings shows the same one as a preview.
final class DockTileView: NSView {
    var label = "" { didSet { if label != oldValue { needsDisplay = true } } }

    /// "↓2.4M ↑312K", without the side where nothing moves.
    static func label(download: Int64, upload: Int64) -> String {
        [("↓", download), ("↑", upload)].filter { $0.1 > 0 }.map { $0.0 + Format.shortSpeed($0.1) }.joined(separator: " ")
    }

    override func draw(_ dirtyRect: NSRect) {
        NSApp.applicationIconImage.draw(in: bounds)
        guard !label.isEmpty else { return }
        let height = bounds.height * 0.21, widest = bounds.width
        func text(_ size: CGFloat) -> NSAttributedString {
            NSAttributedString(string: label, attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold), .foregroundColor: NSColor.white])
        }
        let full = text(height * 0.72), room = widest - height * 0.7
        let line = full.size().width > room ? text(height * 0.72 * room / full.size().width) : full
        let size = line.size(), width = min(size.width + height * 0.8, widest)
        let pill = NSRect(x: bounds.midX - width / 2, y: bounds.minY + bounds.height * 0.03, width: width, height: height)
        NSColor.black.withAlphaComponent(0.8).setFill()
        NSBezierPath(roundedRect: pill, xRadius: height / 2, yRadius: height / 2).fill()
        line.draw(at: NSPoint(x: pill.midX - size.width / 2, y: pill.midY - size.height / 2))
    }
}

// MARK: - Notifications

private final class FinishedNotifications: NSObject, UNUserNotificationCenterDelegate {
    private static let contentKey = "content", folderKey = "folder"

    func requestPermission() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func post(_ torrent: Torrent, _ server: String?) {
        let content = UNMutableNotificationContent()
        content.title = server.map { "Download Finished on \($0)" } ?? "Download Finished"
        content.body = torrent.name
        content.sound = .default
        // On another computer there is nothing for Finder to show.
        if server == nil { content.userInfo = [Self.contentKey: torrent.contentPath, Self.folderKey: torrent.savePath] }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.add(UNNotificationRequest(identifier: torrent.id.uuidString, content: content, trigger: nil))
    }

    /// Show it even while the app is in front.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .sound] }

    /// A click shows the download in Finder.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard let content = info[Self.contentKey] as? String, let folder = info[Self.folderKey] as? String else { return }
        await AppModel.showInFinder(content: content, folder: folder)
    }
}
