import SwiftUI

struct BitTorrentSettingsView: View {
    @AppStorage("enableDHT") private var enableDHT = true
    @AppStorage("enableLSD") private var enableLSD = true
    @AppStorage("encryptionMode") private var encryptionMode = 0
    @AppStorage("anonymousMode") private var anonymousMode = false
    @AppStorage("maxRatioEnabled") private var maxRatioEnabled = false
    @AppStorage("maxRatio") private var maxRatio = 2.0
    @AppStorage("maxSeedingMinutesEnabled") private var maxSeedingMinutesEnabled = false
    @AppStorage("maxSeedingMinutes") private var maxSeedingMinutes = 1440
    @AppStorage("queueingEnabled") private var queueingEnabled = true
    @AppStorage("maxActiveDownloads") private var maxActiveDownloads = 3
    @AppStorage("maxActiveUploads") private var maxActiveUploads = 3
    @AppStorage("maxActiveTotal") private var maxActiveTotal = 5

    var body: some View {
        Form {
            Section("Peer Discovery") {
                Toggle("Enable DHT (decentralized network)", isOn: $enableDHT)
                Toggle("Enable Local Peer Discovery", isOn: $enableLSD)
            }

            Section("Seeding Limits") {
                Toggle("Pause when ratio reaches", isOn: $maxRatioEnabled)
                if maxRatioEnabled {
                    LabeledContent("Ratio:") {
                        TextField("", value: $maxRatio, format: .number).frame(width: 70)
                    }
                }
                Toggle("Pause after seeding (minutes)", isOn: $maxSeedingMinutesEnabled)
                if maxSeedingMinutesEnabled {
                    LabeledContent("Minutes:") {
                        TextField("", value: $maxSeedingMinutes, format: .number).frame(width: 70)
                    }
                }
                Text("Applies to all torrents unless overridden per-torrent in Torrent Limits.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Torrent Queueing") {
                Toggle("Enable queueing", isOn: $queueingEnabled)
                if queueingEnabled {
                    LabeledContent("Max active downloads:") {
                        TextField("", value: $maxActiveDownloads, format: .number).frame(width: 70)
                    }
                    LabeledContent("Max active uploads:") {
                        TextField("", value: $maxActiveUploads, format: .number).frame(width: 70)
                    }
                    LabeledContent("Max active total:") {
                        TextField("", value: $maxActiveTotal, format: .number).frame(width: 70)
                    }
                }
                Text("Torrents beyond these limits wait in the queue. Force Start ignores the queue.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Privacy") {
                Picker("Encryption mode:", selection: $encryptionMode) {
                    Text("Prefer encryption").tag(0)
                    Text("Require encryption").tag(1)
                    Text("Disable encryption").tag(2)
                }
                Toggle("Enable anonymous mode", isOn: $anonymousMode)
                Text("Anonymous mode hides the client fingerprint and disables features that leak identity.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

#Preview {
    BitTorrentSettingsView()
        .frame(width: 540, height: 440)
}
