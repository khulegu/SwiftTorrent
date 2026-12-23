import QuickLookUI
import SwiftUI

/// Space on a .torrent file in Finder. macOS runs this by itself; the app doesn't have to be open.
final class PreviewController: NSViewController, QLPreviewingController {
    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 454))
        preferredContentSize = view.frame.size
    }

    /// When it throws, macOS shows its usual preview: the icon, the name and the size.
    func preparePreviewOfFile(at url: URL) async throws {
        let torrent = try await Task.detached(priority: .userInitiated) { try TorrentSummary(contentsOf: url) }.value
        view.subviews.forEach { $0.removeFromSuperview() }
        let content = NSHostingView(rootView: TorrentSummaryView(torrent: torrent))
        // The panel decides the size, also when it is small, as in the side of a Finder window.
        content.sizingOptions = []
        content.frame = view.bounds
        content.autoresizingMask = [.width, .height]
        view.addSubview(content)
    }
}
