import SwiftUI

struct BehaviorSettingsView: View {
    @AppStorage("confirmOnDelete") private var confirmOnDelete = true
    @AppStorage("alternatingRows") private var alternatingRows = true
    @AppStorage("colorByState") private var colorByState = true
    @AppStorage("dblDownloading") private var dblDownloading = 0
    @AppStorage("dblCompleted") private var dblCompleted = 1

    var body: some View {
        Form {
            Section("Transfer List") {
                Toggle("Confirm when removing torrents", isOn: $confirmOnDelete)
                Toggle("Use alternating row colors", isOn: $alternatingRows)
                Toggle("Use different text colors by torrent state", isOn: $colorByState)
            }
            Section("Action on double-click") {
                Picker("Downloading torrents:", selection: $dblDownloading) {
                    Text("Start / stop torrent").tag(0)
                    Text("Open destination folder").tag(1)
                    Text("No action").tag(2)
                }
                Picker("Completed torrents:", selection: $dblCompleted) {
                    Text("Start / stop torrent").tag(0)
                    Text("Open destination folder").tag(1)
                    Text("No action").tag(2)
                }
            }
        }
        .formStyle(.grouped)
    }
}

#Preview {
    BehaviorSettingsView()
        .frame(width: 540, height: 440)
}
