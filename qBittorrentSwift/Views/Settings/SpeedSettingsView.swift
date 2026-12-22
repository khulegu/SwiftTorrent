import SwiftUI

struct SpeedSettingsView: View {
    @AppStorage("globalDownloadKiB") private var globalDownloadKiB = 0
    @AppStorage("globalUploadKiB") private var globalUploadKiB = 0
    @AppStorage("altDownloadKiB") private var altDownloadKiB = 50
    @AppStorage("altUploadKiB") private var altUploadKiB = 10
    @AppStorage("rateLimitOverhead") private var rateLimitOverhead = true
    @AppStorage("rateLimitUTP") private var rateLimitUTP = true
    @AppStorage("rateLimitLAN") private var rateLimitLAN = false

    var body: some View {
        Form {
            Section(
              header: HStack {
                Image(systemName: "bolt.fill")
                Text("Global Rate Limits")
              },
              footer: Text("Apply caps to all downloads and uploads.")
            ) {
                RateField(
                  label: "Download:",
                  valueKiB: $globalDownloadKiB,
                  systemImage: "arrow.down"
                )
                RateField(
                  label: "Upload:",
                  valueKiB: $globalUploadKiB,
                  systemImage: "arrow.up"
                )
                Text("0 means unlimited. Applied to the whole session.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section(
              header: HStack {
                Image(systemName: "alternatingcurrent")
                Text("Alternative Rate Limits")
              }) {
                RateField(label: "Download:", valueKiB: $altDownloadKiB, systemImage: "arrow.down")
                RateField(label: "Upload:", valueKiB: $altUploadKiB, systemImage: "arrow.up")
                Text("Used while the toolbar throttle (turtle) is on. Scheduling is coming soon.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(
              header: HStack {
                Image(systemName: "gearshape.fill")
                Text("Rate Limits Apply To")
              }) {
                Toggle("Transport overhead (estimated TCP/IP)", isOn: $rateLimitOverhead)
                  .toggleStyle(.checkbox)
              
                Toggle("\u{00B5}TP protocol connections", isOn: $rateLimitUTP)
                  .toggleStyle(.checkbox)

                Toggle("Peers on the local network (LAN)", isOn: $rateLimitLAN)
                  .toggleStyle(.checkbox)

                Text("Whether estimated protocol overhead, \u{00B5}TP peers, and LAN peers count against the limits above.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

#Preview {
    SpeedSettingsView()
        .frame(width: 540, height: 440)
}
