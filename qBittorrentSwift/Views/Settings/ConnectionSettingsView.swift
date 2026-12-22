import SwiftUI

struct ConnectionSettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("listenPort") private var listenPort = 6881
    @AppStorage("randomPort") private var randomPort = false
    @AppStorage("portForwarding") private var portForwarding = true
    @AppStorage("peerProtocol") private var peerProtocol = 0
    @AppStorage("maxConnections") private var maxConnections = 200
    @AppStorage("maxUploads") private var maxUploads = 4
    @AppStorage("maxConnectionsPerTorrent") private var maxConnectionsPerTorrent = 100
    @AppStorage("maxUploadsPerTorrent") private var maxUploadsPerTorrent = 4
    @AppStorage("networkInterface") private var networkInterface = ""
    @AppStorage("networkAddress") private var networkAddress = ""

    @AppStorage("proxyType") private var proxyType = 0
    @AppStorage("proxyHost") private var proxyHost = ""
    @AppStorage("proxyPort") private var proxyPort = 8080
    @AppStorage("proxyLogin") private var proxyLogin = false
    @AppStorage("proxyUser") private var proxyUser = ""
    @AppStorage("proxyHostnames") private var proxyHostnames = true
    @AppStorage("proxyBitTorrent") private var proxyBitTorrent = true
    @AppStorage("proxyPeers") private var proxyPeers = true
    @AppStorage("proxyRSS") private var proxyRSS = true
    @AppStorage("proxyGeneral") private var proxyGeneral = true

    @AppStorage("i2pEnabled") private var i2pEnabled = false
    @AppStorage("i2pHost") private var i2pHost = "127.0.0.1"
    @AppStorage("i2pPort") private var i2pPort = 7656
    @AppStorage("i2pMixed") private var i2pMixed = false

    @AppStorage("ipFilterEnabled") private var ipFilterEnabled = false
    @AppStorage("ipFilterPath") private var ipFilterPath = ""
    @AppStorage("ipFilterTrackers") private var ipFilterTrackers = false
    @AppStorage("bannedPeers") private var bannedPeers = ""
    @State private var filterResult: String?
    @State private var interfaces = NetworkInterfaces.all()

    var body: some View {
        Form {
            Section("Listening Port") {
                Toggle("Choose a new port at every launch", isOn: $randomPort)
                if !randomPort { NumberField("Port for incoming connections", value: $listenPort, in: 0...65535) }
                Toggle("Open the port on my router (UPnP / NAT-PMP)", isOn: $portForwarding)
                Picker("Talk to peers with", selection: $peerProtocol) {
                    Text("TCP and \u{00B5}TP").tag(0)
                    Text("TCP").tag(1)
                    Text("\u{00B5}TP").tag(2)
                }
            }

            Section {
                NumberField("Connections", value: $maxConnections)
                NumberField("Connections per torrent", value: $maxConnectionsPerTorrent)
                NumberField("Upload slots", value: $maxUploads)
                NumberField("Upload slots per torrent", value: $maxUploadsPerTorrent)
            } header: { Text("Limits") } footer: { Text("0 means no limit.") }

            Section {
                Picker("Connection", selection: $networkInterface) {
                    Text("Any").tag("")
                    ForEach(interfaces, id: \.name) { Text("\($0.name)  (\($0.addresses.first ?? ""))").tag($0.name) }
                    if !networkInterface.isEmpty, !interfaces.contains(where: { $0.name == networkInterface }) { Text("\(networkInterface) (not there now)").tag(networkInterface) }
                }
                Picker("Address", selection: $networkAddress) {
                    Text("All").tag("")
                    ForEach(interfaces.filter { networkInterface.isEmpty || $0.name == networkInterface }.flatMap(\.addresses), id: \.self) { Text($0).tag($0) }
                    if !networkAddress.isEmpty, !interfaces.contains(where: { $0.addresses.contains(networkAddress) }) { Text("\(networkAddress) (not there now)").tag(networkAddress) }
                }
            } header: { Text("Network") } footer: {
                Text("Choose your VPN\u{2019}s connection to stop transfers when the VPN goes away.")
            }
            .onChange(of: networkInterface) { networkAddress = "" }

            Section("Proxy") {
                Picker("Type", selection: $proxyType) {
                    Text("None").tag(0)
                    ForEach(ProxyConfiguration.Kind.allCases) { Text($0.label).tag($0.rawValue) }
                }
                if proxyType != 0 {
                    TextField("Host", text: $proxyHost)
                    NumberField("Port", value: $proxyPort, in: 1...65535)
                    if proxyType != ProxyConfiguration.Kind.socks4.rawValue {
                        Toggle("Sign in", isOn: $proxyLogin)
                        if proxyLogin {
                            TextField("User name", text: $proxyUser)
                            KeychainField(title: "Password", item: ProxyConfiguration.passwordItem)
                        }
                    }
                    Toggle("Look up names through the proxy", isOn: $proxyHostnames)
                    Toggle("Use it for BitTorrent", isOn: $proxyBitTorrent)
                    if proxyBitTorrent { Toggle("Use it for connections to peers", isOn: $proxyPeers) }
                    Toggle("Use it for RSS", isOn: $proxyRSS)
                    Toggle("Use it for search and other downloads", isOn: $proxyGeneral)
                }
            }

            Section("I2P") {
                Toggle(isOn: $i2pEnabled) {
                    Text("Use I2P")
                    Text("Needs an I2P router with SAM turned on.")
                }
                if i2pEnabled {
                    TextField("Host", text: $i2pHost)
                    NumberField("Port", value: $i2pPort, in: 1...65535)
                    Toggle("Let I2P torrents use ordinary peers too", isOn: $i2pMixed)
                }
            }

            Section("Blocked Addresses") {
                Toggle("Use a list (.dat, .p2p, .p2b)", isOn: $ipFilterEnabled)
                if ipFilterEnabled {
                    FolderField(title: "List", path: $ipFilterPath, placeholder: "Choose a file", choosesFile: true)
                    HStack {
                        Button("Read It Again") {
                            filterResult = "Reading…"
                            model.engine.reloadIPFilter { filterResult = $0.map { "\($0.formatted()) ranges" } ?? "The list can\u{2019}t be read." }
                        }
                        if let filterResult { Text(filterResult).foregroundStyle(.secondary) }
                    }
                }
                Toggle("Apply it to trackers too", isOn: $ipFilterTrackers)
                DisclosureGroup("Banned by hand") { LinesEditor(text: $bannedPeers).frame(height: 80) }
            }
        }
        .formStyle(.grouped)
    }
}

#Preview {
    ConnectionSettingsView()
        .environment(AppModel())
        .frame(width: 700, height: 560)
}
