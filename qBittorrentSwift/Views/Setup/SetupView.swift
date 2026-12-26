import SwiftUI

/// The window of the first launch: a picture, a question and its answers. Help > Welcome to SwiftTorrent
/// shows it again.
struct SetupView: View {
    @Bindable var setup: Setup
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let size = CGSize(width: 780, height: 480)
    /// The hidden title bar still adds its height to the window.
    private static let titleBar = NSWindow.frameRect(forContentRect: .zero, styleMask: .titled).height

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                SetupBackdrop()
                SetupPicture(page: setup.page).id(setup.page).transition(slide)
            }
            .frame(height: 208)
            .clipped()
            .accessibilityHidden(true)
            ZStack(alignment: .top) {
                SetupQuestion(setup: setup).id(setup.page).transition(slide)
            }
            .frame(maxHeight: .infinity, alignment: .top)
            SetupFooter(setup: setup, finish: close)
        }
        .animation(.easeOut(duration: 0.28), value: setup.page)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea()
        .frame(height: Self.size.height - Self.titleBar)
        .background(SetupWindowLook())
        .task { await setup.look(in: model) }
        // A link that is opened now waits here, and doesn't bring the main window.
        .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        .onOpenURL { setup.open($0) }
        // Something else needed the main window: the menu, or the item in the menu bar.
        .onChange(of: setup.isNeeded) { _, isNeeded in
            if !isNeeded, !setup.isShownAgain { dismissWindow(id: qBittorrentSwiftApp.setupWindow) }
        }
        .onDisappear {
            model.reloadSettings()
            // The lock screen also takes the place of the pages.
            if setup.isNeeded, !setup.isQuitting, !model.isLocked {
                setup.finish()
                openWindow(id: qBittorrentSwiftApp.mainWindow)
            }
        }
    }

    private func close() {
        setup.finish()
        openWindow(id: qBittorrentSwiftApp.mainWindow)
        dismissWindow(id: qBittorrentSwiftApp.setupWindow)
    }

    private var slide: AnyTransition {
        if reduceMotion { return .opacity }
        let way: CGFloat = setup.goesForward ? 26 : -26
        return .asymmetric(insertion: .offset(x: way).combined(with: .opacity), removal: .opacity)
    }
}

/// Only the close button, and the whole window can be dragged.
private struct SetupWindowLook: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Finder() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Finder: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.isMovableByWindowBackground = true
            window.standardWindowButton(.miniaturizeButton)?.isHidden = true
            window.standardWindowButton(.zoomButton)?.isHidden = true
        }
    }
}

// MARK: - The buttons

private struct SetupFooter: View {
    let setup: Setup
    let finish: () -> Void
    @State private var isAsking = false
    @Environment(AppModel.self) private var model
    /// Changes when the app comes to the front, because another app may have changed it.
    @State private var opensTorrents = OpenedItem.allCases.allSatisfy(\.isOurs)

    var body: some View {
        HStack(spacing: 8) {
            if setup.number > 0 {
                Button("Back", systemImage: "chevron.left") { setup.go(-1) }
                    .labelStyle(.iconOnly)
                    .keyboardShortcut(.leftArrow, modifiers: [])
            }
            SetupDots(count: setup.pages.count, current: setup.number)
            Spacer()
            if asks { Button("Not Now", action: notNow) }
            Button(title, action: go)
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(setup.page == .move && asks && (setup.chosenParts.isEmpty || setup.isQBittorrentRunning))
        }
        .controlSize(.large)
        .disabled(isAsking || !setup.hasLooked)
        .padding(.horizontal, 24)
        .padding(.bottom, 20)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            opensTorrents = OpenedItem.allCases.allSatisfy(\.isOurs)
            Task { await setup.readNotifications() }
        }
    }

    /// The page wants a yes or no, and there was no yes yet.
    private var asks: Bool {
        switch setup.page {
        case .links: !opensTorrents
        case .move: setup.brought == nil && setup.library != nil
        case .notifications: setup.notifications == .notDetermined || setup.notifications == nil
        default: false
        }
    }

    private var title: String {
        switch setup.page {
        case .hello: "Get Started"
        case .links where asks: "Use SwiftTorrent"
        case .move where asks: "Bring Them"
        case .notifications where asks: "Turn On"
        case .ready: "Open SwiftTorrent"
        default: "Continue"
        }
    }

    private func go() {
        switch setup.page {
        case .links where asks:
            ask {
                // One after the other, because macOS may ask about each.
                for item in OpenedItem.allCases where !item.isOurs { try? await item.useThisApp() }
                opensTorrents = OpenedItem.allCases.allSatisfy(\.isOurs)
            }
        case .move where asks: setup.bring(to: model)
        case .notifications where asks: ask { await setup.turnOnNotifications() }
        case .ready: finish()
        default: setup.go(1)
        }
    }

    private func ask(_ question: @escaping () async -> Void) {
        isAsking = true
        Task {
            await question()
            isAsking = false
            setup.go(1)
        }
    }

    private func notNow() {
        // Otherwise macOS asks at the first torrent, right after a no.
        if setup.page == .notifications { UserDefaults.standard.set(false, forKey: "notifyOnCompletion") }
        setup.go(1)
    }
}

private struct SetupDots: View {
    let count: Int
    let current: Int

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index == current ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                    .frame(width: index == current ? 16 : 6, height: 6)
            }
        }
        .padding(.leading, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Page \(current + 1) of \(count)")
    }
}

#Preview {
    SetupView(setup: .shared).environment(AppModel())
}
