import SwiftUI

struct BehaviorSettingsView: View {
    @AppStorage(Appearance.key) private var appearance = Appearance.system
    @AppStorage("confirmOnDelete") private var confirmOnDelete = true
    @AppStorage("trashFilesAtFirst") private var trashFilesAtFirst = false
    @AppStorage("alternatingRows") private var alternatingRows = false
    @AppStorage("colorByState") private var colorByState = false
    @AppStorage(StatusIconStyle.key) private var statusIcons = StatusIconStyle.signs
    @AppStorage(StatusIconStyle.animatesKey) private var animatesStatusIcons = true
    @AppStorage("dblDownloading") private var dblDownloading = 0
    @AppStorage("dblCompleted") private var dblCompleted = 1
    @AppStorage("showDockSpeeds") private var showDockSpeeds = true
    @AppStorage("notifyOnCompletion") private var notifyOnCompletion = true
    @AppStorage("preventSleepDownloading") private var preventSleepDownloading = false
    @AppStorage("preventSleepSeeding") private var preventSleepSeeding = false

    @AppStorage("showSearchTab") private var showSearchTab = true
    @AppStorage("rssEnabled") private var rssEnabled = true
    @AppStorage("lockPassword") private var lockPassword = ""
    @AppStorage("lockAtLaunch") private var lockAtLaunch = false

    var body: some View {
        Form {
            Section {
                Picker("Appearance", selection: $appearance) {
                    ForEach(Appearance.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .onChange(of: appearance) { appearance.apply() }
            }
            DefaultAppSection()
            Section("Transfer List") {
                Toggle("Confirm when removing torrents", isOn: $confirmOnDelete)
                Toggle("Tick \u{201C}Also move the files to the Trash\u{201D} at first", isOn: $trashFilesAtFirst)
                    .disabled(!confirmOnDelete)
                Picker("Status icons", selection: $statusIcons) {
                    ForEach(StatusIconStyle.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Animate the icons for metadata, checking and moving", isOn: $animatesStatusIcons)
                    .disabled(statusIcons == .circles)
                Toggle("Use alternating row colors", isOn: $alternatingRows)
                Toggle("Color the status by torrent state", isOn: $colorByState)
            }
            PosterSettingsSection()
            Section("Action on double-click") {
                Picker("Downloading torrents:", selection: $dblDownloading) {
                    Text("Start / stop torrent").tag(0)
                    Text("Show in Finder").tag(1)
                    Text("No action").tag(2)
                }
                Picker("Completed torrents:", selection: $dblCompleted) {
                    Text("Start / stop torrent").tag(0)
                    Text("Show in Finder").tag(1)
                    Text("No action").tag(2)
                }
            }
            Section("Sidebar") {
                Toggle("Show Search", isOn: $showSearchTab)
                Toggle("Show RSS", isOn: $rssEnabled)
            }
            Section {
                NewPasswordRow(title: "Password", hash: $lockPassword)
                if !lockPassword.isEmpty { Toggle("Lock when SwiftTorrent opens", isOn: $lockAtLaunch) }
            } header: { Text("Lock") } footer: {
                Text("File > Lock SwiftTorrent hides the windows until the password is typed. Transfers go on.")
            }
            MenuBarSettingsSection()
            Section("Dock") {
                DockPreview(showsSpeeds: showDockSpeeds)
                Toggle("Show speeds on the Dock icon", isOn: $showDockSpeeds)
            }
            Section("macOS") {
                Toggle("Notify me when a download finishes", isOn: $notifyOnCompletion)
                Toggle("Keep the Mac awake while downloading", isOn: $preventSleepDownloading)
                Toggle("Keep the Mac awake while seeding", isOn: $preventSleepSeeding)
            }
            if Updates.shared.isAvailable { UpdateSettingsSection(updates: Updates.shared) }
        }
        .formStyle(.grouped)
    }
}

#Preview {
    BehaviorSettingsView()
        .environment(AppModel())
        .frame(width: 540, height: 1200)
}
