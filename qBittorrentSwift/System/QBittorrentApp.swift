import AppKit
import SwiftUI

/// The original qBittorrent as a running app. It writes its files when it quits; until then they may
/// be out of date.
@MainActor
enum QBittorrentApp {
    /// To try the import while the real one goes on: QBT_IGNORE_QBITTORRENT=1
    static var isRunning: Bool { !isIgnored && !instances.isEmpty }
    private static let isIgnored = ProcessInfo.processInfo.environment["QBT_IGNORE_QBITTORRENT"] == "1"

    static func quit() { instances.forEach { $0.terminate() } }

    private static var instances: [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: QBittorrentLibrary.bundleIdentifier)
    }
}

extension View {
    /// Keeps up with whether it runs. `quit` is called when it has just saved everything.
    func watchesQBittorrent(_ isRunning: Binding<Bool>, quit: @escaping () -> Void) -> some View {
        task {
            while !Task.isCancelled {
                let isRunningNow = QBittorrentApp.isRunning
                if isRunning.wrappedValue, !isRunningNow { quit() }
                if isRunning.wrappedValue != isRunningNow { isRunning.wrappedValue = isRunningNow }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}

struct QuitQBittorrentWarning: View {
    var body: some View {
        DialogWarning(text: "Quit qBittorrent first, so it saves its latest progress.") {
            Button("Quit qBittorrent", action: QBittorrentApp.quit)
        }
    }
}
