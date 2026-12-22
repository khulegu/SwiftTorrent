import SwiftUI

struct ConnectionSettingsView: View {
    @AppStorage("listenPort") private var listenPort = 6881
    @AppStorage("portForwarding") private var portForwarding = true
    @AppStorage("maxConnections") private var maxConnections = 200
    @AppStorage("maxUploads") private var maxUploads = 4

    var body: some View {
        Form {
            Section("Listening Port") {
                LabeledContent("Port for incoming connections:") {
                    TextField("", value: $listenPort, format: .number.grouping(.never))
                        .frame(width: 90)
                }
                Toggle("Use UPnP / NAT-PMP port forwarding from my router", isOn: $portForwarding)
            }

            Section("Connections Limits") {
                LabeledContent("Global maximum number of connections:") {
                    TextField("", value: $maxConnections, format: .number)
                        .frame(width: 90)
                }
                LabeledContent("Maximum number of upload slots:") {
                    TextField("", value: $maxUploads, format: .number)
                        .frame(width: 90)
                }
            }
        }
        .formStyle(.grouped)
    }
}

#Preview {
    ConnectionSettingsView()
        .frame(width: 540, height: 440)
}
