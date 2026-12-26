import SwiftUI

struct GeneralSettingsView: View {
    @AppStorage("confirmOnDelete") private var confirmOnDelete = true
    @AppStorage("trashFilesAtFirst") private var trashFilesAtFirst = false
    @AppStorage("dblDownloading") private var dblDownloading = 0
    @AppStorage("dblCompleted") private var dblCompleted = 1
    @AppStorage("notifyOnCompletion") private var notifyOnCompletion = true
    @AppStorage("preventSleepDownloading") private var preventSleepDownloading = false
    @AppStorage("preventSleepSeeding") private var preventSleepSeeding = false
    @AppStorage("lockPassword") private var lockPassword = ""
    @AppStorage(SpotlightIndex.key) private var showInSpotlight = true
    @AppStorage("lockAtLaunch") private var lockAtLaunch = false

    var body: some View {
        SettingsForm {
            DefaultAppSection()
            SettingsSection("Removing Torrents") {
                Toggle("Confirm when removing torrents", isOn: $confirmOnDelete)
                Toggle("Tick \u{201C}Also move the files to the Trash\u{201D} at first", isOn: $trashFilesAtFirst)
                    .disabled(!confirmOnDelete)
            }
            SettingsSection("Action on Double-Click") {
                action("Downloading torrents", $dblDownloading)
                action("Completed torrents", $dblCompleted)
            }
            SettingsSection("macOS") {
                Toggle("Notify me when a download finishes", isOn: $notifyOnCompletion)
                Toggle("Keep the Mac awake while downloading", isOn: $preventSleepDownloading)
                Toggle("Keep the Mac awake while seeding", isOn: $preventSleepSeeding)
            }
            SettingsSection("Spotlight") {
                Toggle("Show my torrents in Spotlight", isOn: lockPassword.isEmpty ? $showInSpotlight : .constant(false))
                    .disabled(!lockPassword.isEmpty)
            } footer: {
                Text(lockPassword.isEmpty ? "Only the torrents of this Mac. The actions, like Add Torrent Link, are always there."
                     : "Not while SwiftTorrent has a password, because anybody at this Mac could read their names.")
            }
            SettingsSection("Lock") {
                NewPasswordRow(title: "Password", hash: $lockPassword)
                if !lockPassword.isEmpty { Toggle("Lock when SwiftTorrent opens", isOn: $lockAtLaunch) }
            } footer: {
                Text("File > Lock SwiftTorrent hides the windows until the password is typed. Transfers go on.")
            }
        }
    }

    private func action(_ title: String, _ choice: Binding<Int>) -> some View {
        Picker(title, selection: choice) {
            Text("Start / stop torrent").tag(0)
            Text("Show in Finder").tag(1)
            Text("No action").tag(2)
        }
    }
}

#Preview {
    GeneralSettingsView()
        .environment(AppModel())
        .frame(width: 540, height: 640)
}
