import SwiftUI
import UserNotifications

/// What a page asks, and the choices.
struct SetupQuestion: View {
    let setup: Setup

    var body: some View {
        VStack(spacing: 5) {
            Text(title).font(.system(size: 23, weight: .bold)).accessibilityAddTraits(.isHeader)
            Text(note).foregroundStyle(.secondary).frame(maxWidth: 640)
            answers.padding(.top, 9)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, setup.page == .move ? 32 : 60)
        .padding(.top, 20)
    }

    private var title: String {
        switch setup.page {
        case .hello: "Welcome to SwiftTorrent"
        case .folder: "Where should downloads go?"
        case .links: "Open torrents with SwiftTorrent?"
        case .move: setup.brought == nil ? "Move from qBittorrent?" : "Moved from qBittorrent"
        case .notifications: "Hear when a download is finished?"
        case .share: "How much should you share?"
        case .look: "Light or dark?"
        case .table: "How much do you want to see?"
        case .menuBar: "What do you want in the menu bar?"
        case .ready: "You are ready"
        }
    }

    private var note: String {
        switch setup.page {
        case .hello: "A torrent app made for the Mac. A few short questions, and you are ready."
        case .folder: "You can still choose another folder for each torrent."
        case .links: "Click a magnet link in your browser, or a torrent file in Finder, and it opens here."
        case .move where setup.brought != nil:
            setup.chosenParts.contains(.settings) ? "The next pages already have your answers from there. Just check them." : "Your files stay where they are, and qBittorrent isn\u{2019}t changed."
        case .move: "Choose what comes along. Your files stay where they are, and qBittorrent isn\u{2019}t changed."
        case .notifications: "macOS shows a message, also when the window is closed. A click on it shows the file in Finder."
        case .share: "A torrent also sends the file to other people. That keeps it alive.\nShare only what you are allowed to share."
        case .look: "This window changes at once, so you see what you get."
        case .table: "You can change it later, in Settings > Interface."
        case .menuBar: "It opens a small list of your torrents, also when the window is closed."
        case .ready: "Three things that are good to know:"
        }
    }

    @ViewBuilder
    private var answers: some View {
        switch setup.page {
        case .hello: EmptyView()
        case .folder: FolderChoices()
        case .links: LinksAnswer()
        case .move: MoveAnswer(setup: setup)
        case .notifications: NotificationsAnswer(status: setup.notifications)
        case .share: ShareChoices()
        case .look: LookChoices()
        case .table: TableChoices()
        case .menuBar: MenuBarChoices()
        case .ready: SetupTips()
        }
    }
}

// MARK: - Choices

/// Radio buttons as cards, next to each other.
private struct SetupChoices<Value: Hashable>: View {
    struct Choice { var value: Value, name: String, note = "" }
    let choices: [Choice]
    let chosen: Value?
    let choose: (Value) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(choices, id: \.value) { choice in
                let isChosen = choice.value == chosen
                Button { choose(choice.value) } label: {
                    HStack(spacing: 10) {
                        Circle()
                            .strokeBorder(isChosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary), lineWidth: isChosen ? 5 : 1.5)
                            .frame(width: 16, height: 16)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(choice.name).fontWeight(.medium)
                            if !choice.note.isEmpty { Text(choice.note).font(.callout).foregroundStyle(.secondary) }
                        }
                        Spacer(minLength: 0)
                    }
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, minHeight: 42, maxHeight: .infinity)
                    .background(isChosen ? AnyShapeStyle(.tint.opacity(0.11)) : AnyShapeStyle(.quinary), in: .rect(cornerRadius: 11))
                    .overlay { if isChosen { RoundedRectangle(cornerRadius: 11).strokeBorder(.tint, lineWidth: 1.5) } }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct FolderChoices: View {
    @AppStorage("downloadPath") private var path = ""
    private enum Choice { case downloads, own, other }
    private static let downloads = URL.homeDirectory.appending(path: "Downloads").path
    private static let own = downloads + "/SwiftTorrent"

    var body: some View {
        SetupChoices(choices: [.init(value: .downloads, name: "Downloads", note: "The folder that you know"),
                               .init(value: .own, name: "A new folder", note: "SwiftTorrent, in Downloads"),
                               .init(value: .other, name: "Another folder…", note: chosen == .other ? (current as NSString).abbreviatingWithTildeInPath : "On an external disk, for example")],
                     chosen: chosen, choose: choose)
    }

    private var current: String { path.isEmpty ? TorrentSettings.downloadPath : path }
    private var chosen: Choice { current == Self.downloads ? .downloads : current == Self.own ? .own : .other }

    private func choose(_ choice: Choice) {
        switch choice {
        case .downloads: path = Self.downloads
        case .own: path = Self.own
        case .other: if let folder = FolderField.chooseFolder(from: current) { path = folder }
        }
    }
}

private struct ShareChoices: View {
    @AppStorage("maxRatioEnabled") private var isLimited = false
    @AppStorage("maxRatio") private var ratio = 2.0

    var body: some View {
        // 0 = no limit. Another ratio from Settings is none of the three.
        SetupChoices(choices: [.init(value: 1.0, name: "The same amount", note: "Download 1 GiB, share 1 GiB"),
                               .init(value: 2.0, name: "Twice as much", note: "Download 1 GiB, share 2 GiB"),
                               .init(value: 0.0, name: "No limit", note: "Until you stop the torrent")],
                     chosen: isLimited ? ratio : 0) { value in
            isLimited = value > 0
            if value > 0 { ratio = value }
        }
    }
}

private struct LookChoices: View {
    @AppStorage(Appearance.key) private var appearance = Appearance.system

    var body: some View {
        SetupChoices(choices: [.init(value: .system, name: "Same as my Mac", note: "Also in the evening"),
                               .init(value: .light, name: "Light", note: "Always"), .init(value: .dark, name: "Dark", note: "Always")],
                     chosen: appearance) { appearance = $0; $0.apply() }
    }
}

private struct TableChoices: View {
    @AppStorage(TableLook.key) private var look = TableLook.expanded

    var body: some View {
        SetupChoices(choices: [.init(value: .minimal, name: TableLook.minimal.label, note: "Long names, fewer columns"),
                               .init(value: .expanded, name: TableLook.expanded.label, note: "Every number, as in qBittorrent")],
                     chosen: look) { look = $0 }
    }
}

private struct MenuBarChoices: View {
    @AppStorage("showMenuBarExtra") private var isShown = true
    private var setting = MenuBarSpeedsSetting()
    private enum Choice { case speed, icon, nothing }

    var body: some View {
        SetupChoices(choices: [.init(value: .speed, name: "The icon and the speed"), .init(value: .icon, name: "Only the icon"), .init(value: .nothing, name: "Nothing")],
                     chosen: chosen, choose: choose)
    }

    private var chosen: Choice { !isShown ? .nothing : setting.hasDownload || setting.hasUpload ? .speed : .icon }

    private func choose(_ choice: Choice) {
        isShown = choice != .nothing
        guard isShown, choice != chosen else { return }
        setting.hasIcon = true
        setting.hasDownload = choice == .speed
        setting.hasUpload = false
    }
}

// MARK: - Answers that are not a choice

private struct SetupDone: View {
    let text: String
    var body: some View { Label(text, systemImage: "checkmark").fontWeight(.medium).foregroundStyle(QB.downloading) }
}

/// A card for each thing that qBittorrent has.
private struct MoveAnswer: View {
    @Bindable var setup: Setup
    @Environment(AppModel.self) private var model
    @State private var isChoosing = false

    var body: some View {
        Group {
            if let brought = setup.brought {
                VStack(spacing: 5) {
                    SetupDone(text: "\(brought.formatted(.list(type: .and))) added")
                    if let note = setup.noteAfterMove { Text(note).foregroundStyle(.secondary) }
                }
            } else if setup.isQBittorrentRunning {
                QuitQBittorrentWarning().multilineTextAlignment(.leading).frame(width: 520)
            } else if let library = setup.library {
                HStack(spacing: 8) {
                    ForEach(library.parts, id: \.self) { part in card(part, of: library) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: CGFloat(library.parts.count) * 200)
                Button("Choose One by One…") { isChoosing = true }.buttonStyle(.link).padding(.top, 5)
            }
        }
        .watchesQBittorrent($setup.isQBittorrentRunning) { Task { await setup.readQBittorrent(for: model) } }
        .sheet(isPresented: $isChoosing) {
            ImportSheet(parts: setup.chosenParts) { setup.didBring($0, $1) }.multilineTextAlignment(.leading)
        }
    }

    private func card(_ part: QBittorrentLibrary.Part, of library: QBittorrentLibrary) -> some View {
        let isOn = setup.chosenParts.contains(part)
        return Toggle(isOn: Binding(get: { isOn }, set: { if $0 { setup.chosenParts.insert(part) } else { setup.chosenParts.remove(part) } })) {
            VStack(alignment: .leading, spacing: 1) {
                Text(part.label).fontWeight(.medium)
                Text(note(part, of: library)).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.leading, 5)
        }
        .toggleStyle(CardCheckbox())
        .help(part == .settings ? library.settingsText : "")
    }

    private func note(_ part: QBittorrentLibrary.Part, of library: QBittorrentLibrary) -> String {
        switch part {
        case .torrents: "\(library.entries.count.formatted()), with progress"
        case .categories: library.summary([.categories]).joined(separator: ", ")
        case .settings: "\(library.settings.count): " + library.settings.map(\.label.lowercasedFirst).joined(separator: ", ")
        case .plugins: SearchStore.python == nil ? "\(library.plugins.count), need Python" : String(library.plugins.count)
        }
    }
}

/// A checkbox that is a card, like the choices of the other pages.
private struct CardCheckbox: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 4) {
                Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                    .font(.title3)
                    .foregroundStyle(configuration.isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                    .accessibilityHidden(true)
                configuration.label
                Spacer(minLength: 0)
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 42, maxHeight: .infinity)
            .background(configuration.isOn ? AnyShapeStyle(.tint.opacity(0.11)) : AnyShapeStyle(.quinary), in: .rect(cornerRadius: 11))
            .overlay { if configuration.isOn { RoundedRectangle(cornerRadius: 11).strokeBorder(.tint, lineWidth: 1.5) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

private struct LinksAnswer: View {
    @State private var app: URL?
    @State private var isOurs = false

    var body: some View {
        Group {
            if isOurs {
                SetupDone(text: "SwiftTorrent opens them now")
            } else if let app {
                Text("\(OpenedItem.name(of: app)) opens them now.").foregroundStyle(.secondary)
            }
        }
        .onAppear(perform: read)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in read() }
    }

    private func read() {
        isOurs = OpenedItem.allCases.allSatisfy(\.isOurs)
        app = OpenedItem.allCases.first { !$0.isOurs && $0.app != nil }?.app
    }
}

private struct NotificationsAnswer: View {
    let status: UNAuthorizationStatus?

    var body: some View {
        switch status {
        case .authorized, .provisional: SetupDone(text: "Notifications are on")
        case .denied: Text("They are off for SwiftTorrent. You can turn them on in System Settings > Notifications.").foregroundStyle(.secondary)
        default: EmptyView()
        }
    }
}

private struct SetupTips: View {
    var body: some View {
        HStack(spacing: 26) {
            tip("arrow.down.doc", "Drop a torrent file on the window")
            tip("link", "Copy a magnet link, then press \(Text("⌘V").bold())")
            tip("magnifyingglass", "Press \(Text("⌘F").bold()) to find anything")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func tip(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.title2).foregroundStyle(.tint).frame(width: 24).accessibilityHidden(true)
            Text(text).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }
}
