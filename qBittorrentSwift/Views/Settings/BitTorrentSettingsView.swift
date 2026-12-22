import SwiftUI

struct BitTorrentSettingsView: View {
    @AppStorage("enableDHT") private var enableDHT = true
    @AppStorage("enablePeX") private var enablePeX = true
    @AppStorage("enableLSD") private var enableLSD = true
    @AppStorage("encryptionMode") private var encryptionMode = 0
    @AppStorage("anonymousMode") private var anonymousMode = false
    @AppStorage("maxRatioEnabled") private var maxRatioEnabled = false
    @AppStorage("maxRatio") private var maxRatio = 2.0
    @AppStorage("maxSeedingMinutesEnabled") private var maxSeedingMinutesEnabled = false
    @AppStorage("maxSeedingMinutes") private var maxSeedingMinutes = 1440
    @AppStorage("maxInactiveMinutesEnabled") private var maxInactiveMinutesEnabled = false
    @AppStorage("maxInactiveMinutes") private var maxInactiveMinutes = 1440
    @AppStorage("shareLimitAction") private var shareLimitAction = 0
    @AppStorage("ignoreSlowTorrents") private var ignoreSlowTorrents = false
    @AppStorage("slowDownloadKiB") private var slowDownloadKiB = 2
    @AppStorage("slowUploadKiB") private var slowUploadKiB = 2
    @AppStorage("slowSeconds") private var slowSeconds = 60
    @AppStorage("extraTrackersEnabled") private var extraTrackersEnabled = false
    @AppStorage("extraTrackers") private var extraTrackers = ""
    @AppStorage("extraTrackersURLEnabled") private var extraTrackersURLEnabled = false
    @AppStorage("extraTrackersURL") private var extraTrackersURL = ""
    @AppStorage("extraTrackersFetched") private var extraTrackersFetched = ""
    @Environment(AppModel.self) private var model
    @AppStorage("queueingEnabled") private var queueingEnabled = true
    @AppStorage("maxActiveDownloads") private var maxActiveDownloads = 3
    @AppStorage("maxActiveUploads") private var maxActiveUploads = 3
    @AppStorage("maxActiveTotal") private var maxActiveTotal = 5

    var body: some View {
        Form {
            Section("Peer Discovery") {
                Toggle("Enable DHT (decentralized network)", isOn: $enableDHT)
                Toggle(isOn: $enablePeX) {
                    Text("Enable Peer Exchange (PeX)")
                    Text("Takes effect the next time the app opens.")
                }
                Toggle("Enable Local Peer Discovery", isOn: $enableLSD)
            }

            Section("Stop Seeding") {
                Toggle("When the ratio reaches", isOn: $maxRatioEnabled)
                if maxRatioEnabled {
                    LabeledContent("Ratio:") {
                        TextField("", value: $maxRatio, format: .number).frame(width: 70)
                    }
                }
                Toggle("After seeding for some time", isOn: $maxSeedingMinutesEnabled)
                if maxSeedingMinutesEnabled {
                    LabeledContent("Minutes:") {
                        TextField("", value: $maxSeedingMinutes, format: .number).frame(width: 70)
                    }
                }
                Toggle("After some time without a transfer", isOn: $maxInactiveMinutesEnabled)
                if maxInactiveMinutesEnabled { NumberField("Minutes:", value: $maxInactiveMinutes) }
                Picker("Then", selection: $shareLimitAction) { ForEach(ShareLimitAction.allCases) { Text($0.label).tag($0.rawValue) } }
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
                if queueingEnabled {
                    Toggle("Don\u{2019}t count slow torrents", isOn: $ignoreSlowTorrents)
                    if ignoreSlowTorrents {
                        NumberField("Slow is a download below", value: $slowDownloadKiB, unit: "KiB/s")
                        NumberField("and an upload below", value: $slowUploadKiB, unit: "KiB/s")
                        NumberField("for", value: $slowSeconds, in: 1...86400, unit: "seconds")
                    }
                }
                Text("Torrents beyond these limits wait in the queue. Force Start ignores the queue.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Trackers for New Downloads") {
                ListSetting(title: "Add these trackers", note: "One per line. Private torrents ignore them.", isOn: $extraTrackersEnabled, text: $extraTrackers)
                Toggle("Add trackers from a list on the web", isOn: $extraTrackersURLEnabled)
                if extraTrackersURLEnabled {
                    TextField("Address", text: $extraTrackersURL, prompt: Text("https://…")).onSubmit { model.fetchExtraTrackers() }
                    HStack {
                        Button("Fetch Now") { model.fetchExtraTrackers() }
                        Text("\(extraTrackersFetched.split(whereSeparator: \.isNewline).count) trackers").foregroundStyle(.secondary)
                    }
                }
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
        .environment(AppModel())
        .frame(width: 540, height: 440)
}
