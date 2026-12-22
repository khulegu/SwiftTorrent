import Sparkle
import SwiftUI

/// Looks for new versions and installs them, with Sparkle and its standard windows. The address
/// of the list and the key that updates must be signed with are in Info.plist.
@MainActor @Observable
final class Updates {
    static let shared = Updates()

    private(set) var canCheck = false
    @ObservationIgnored private let controller: SPUStandardUpdaterController?
    @ObservationIgnored private var observation: NSKeyValueObservation?

    /// A build without the key can't tell a real update from a false one, so it has no updater.
    var isAvailable: Bool { controller != nil }

    private init() {
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        let isPreview = ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
        controller = key.isEmpty || isPreview ? nil
            : SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
    }

    func start() {
        guard let controller, observation == nil else { return }
        observation = controller.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] updater, _ in
            MainActor.assumeIsolated { self?.canCheck = updater.canCheckForUpdates }
        }
        controller.startUpdater()
    }

    func check() { controller?.checkForUpdates(nil) }

    var checksAutomatically: Bool {
        get { access(keyPath: \.checksAutomatically); return controller?.updater.automaticallyChecksForUpdates ?? false }
        set { withMutation(keyPath: \.checksAutomatically) { controller?.updater.automaticallyChecksForUpdates = newValue } }
    }

    var installsAutomatically: Bool {
        get { access(keyPath: \.installsAutomatically); return controller?.updater.automaticallyDownloadsUpdates ?? false }
        set { withMutation(keyPath: \.installsAutomatically) { controller?.updater.automaticallyDownloadsUpdates = newValue } }
    }
}

struct UpdateSettingsSection: View {
    @Bindable var updates: Updates

    var body: some View {
        Section {
            Toggle("Check for updates automatically", isOn: $updates.checksAutomatically)
            Toggle("Install updates when SwiftTorrent quits", isOn: $updates.installsAutomatically)
                .disabled(!updates.checksAutomatically)
        } header: { Text("Updates") } footer: {
            Text("SwiftTorrent asks GitHub once a day if there is a new version.")
        }
    }
}
