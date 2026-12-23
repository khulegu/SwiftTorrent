import SwiftUI

/// The About window: only what the app is. Everything legal is in the Licenses window.
struct AboutView: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSImage(named: NSImage.applicationIconName) ?? NSImage())
                .resizable()
                .frame(width: 128, height: 128)
                .accessibilityHidden(true)
            Text("SwiftTorrent")
                .font(.title.bold())
                .padding(.top, 6)
            VersionButton()
            Text("Modelled on qBittorrent, but not made by the qBittorrent project.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
            HStack {
                Button("Licenses…") { openWindow(id: qBittorrentSwiftApp.licensesWindow) }
                if Updates.shared.isAvailable {
                    Button("Check for Updates…") { Updates.shared.check() }.disabled(!Updates.shared.canCheck)
                }
            }
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .padding(.top, 18)
            Text("© 2026 Khulegu")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 18)
        }
        .padding(EdgeInsets(top: 10, leading: 24, bottom: 20, trailing: 24))
        .frame(width: 310)
        .modifier(OnlyCloses())
    }
}

/// The version. A click copies it, with the version of macOS, for a bug report.
private struct VersionButton: View {
    @State private var isCopied = false

    var body: some View {
        Button {
            let system = ProcessInfo.processInfo.operatingSystemVersion
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString("SwiftTorrent \(AppFolders.version) (\(build)), macOS \(system.majorVersion).\(system.minorVersion).\(system.patchVersion)", forType: .string)
            isCopied = true
            AccessibilityNotification.Announcement("Copied").post()
        } label: {
            // The two texts take the same place, so nothing moves.
            ZStack {
                Text("Version \(AppFolders.version) (\(build))").opacity(isCopied ? 0 : 1)
                Text("Copied").opacity(isCopied ? 1 : 0).accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help("Copy the version, for a bug report")
        .task(id: isCopied) {
            guard isCopied, (try? await Task.sleep(for: .seconds(1.2))) != nil else { return }
            isCopied = false
        }
    }

    private var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "" }
}

/// An About window has nothing to put away in the Dock.
private struct OnlyCloses: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content.windowMinimizeBehavior(.disabled).windowResizeBehavior(.disabled).windowFullScreenBehavior(.disabled)
        } else {
            content
        }
    }
}

#Preview {
    AboutView()
}
