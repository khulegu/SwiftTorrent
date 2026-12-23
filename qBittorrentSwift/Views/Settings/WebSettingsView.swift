import SwiftUI

struct WebSettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("webEnabled") private var isEnabled = false
    @AppStorage("webEverywhere") private var isEverywhere = false
    @AppStorage("webPort") private var port = 8080
    @AppStorage("webUser") private var user = "admin"
    @AppStorage("webPassword") private var password = ""
    @AppStorage("webTrustLocal") private var trustLocal = false
    @AppStorage("webHTTPS") private var usesHTTPS = false
    @AppStorage("webCertificate") private var certificate = ""
    @AppStorage("webBanAfter") private var banAfter = 5
    @AppStorage("webBanSeconds") private var banSeconds = 3600
    @AppStorage("webSessionSeconds") private var sessionSeconds = 3600
    @AppStorage("webHosts") private var hosts = ""
    @AppStorage("webHeaders") private var headers = ""
    @AppStorage("webFolderEnabled") private var usesFolder = false
    @AppStorage("webFolder") private var folder = ""
    @AppStorage("dyndnsEnabled") private var usesDynamicDNS = false
    @AppStorage("dyndnsService") private var dynamicDNSService = 0
    @AppStorage("dyndnsHost") private var dynamicDNSHost = ""
    @AppStorage("dyndnsUser") private var dynamicDNSUser = ""
    @AppStorage("trackerEnabled") private var trackerEnabled = false
    @AppStorage("trackerPort") private var trackerPort = 9000
    @State private var hasKey = false
    @State private var newKey: String?

    var body: some View {
        SettingsForm {
            SettingsSection("Browser") {
                Toggle("Control SwiftTorrent from a browser", isOn: $isEnabled)
                if isEnabled {
                    TextField("Name", text: $user)
                    NewPasswordRow(title: "Password", hash: $password, canRemove: false)
                    NumberField("Port", value: $port, in: 1...65535)
                    Picker("Who can reach it", selection: $isEverywhere) {
                        Text("Only this Mac").tag(false)
                        Text("Every device that can reach this Mac").tag(true)
                    }
                    if let problem = model.web.problem {
                        Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(QB.error)
                    } else if model.web.isRunning, let url = URL(string: "\(usesHTTPS ? "https" : "http")://localhost:\(port)") {
                        LabeledContent("Address") { Link(url.absoluteString, destination: url) }
                    }
                }
            } footer: {
                Text("Phone apps and programs made for qBittorrent\u{2019}s web interface can connect too." + (isEverywhere && !usesHTTPS ? " Without HTTPS, others on the network could read the password." : ""))
            }
            if isEnabled {
                SettingsSection("Security") {
                    Toggle("Use HTTPS", isOn: $usesHTTPS)
                    if usesHTTPS {
                        FolderField(title: "Certificate and key (.p12)", path: $certificate, placeholder: "Choose a file", choosesFile: true)
                        KeychainField(title: "Its password", item: WebInterface.certificateItem)
                    }
                    Toggle("No password from this Mac itself", isOn: $trustLocal)
                    NumberField("Ban after", value: $banAfter, in: 1...1000, unit: "wrong tries")
                    NumberField("Ban for", value: $banSeconds, in: 1...31_536_000, unit: "seconds")
                    NumberField("Sign out after", value: $sessionSeconds, in: 60...31_536_000, unit: "idle seconds")
                    TextField("Allowed names", text: $hosts, prompt: Text("home.example.com, *.lan"))
                    LabeledContent("API key") {
                        HStack {
                            if let newKey { Text(newKey).font(.caption.monospaced()).textSelection(.enabled).lineLimit(1).truncationMode(.middle) }
                            else { Text(hasKey ? "Set" : "None").foregroundStyle(.secondary) }
                            if hasKey { Button("Remove") { setKey(nil) } }
                            Button("New Key") { setKey(WebInterface.newAPIKey()) }
                        }
                    }
                    .help("Programs can send it instead of signing in: Authorization: Bearer …")
                }
                SettingsSection("Page") {
                    Toggle("Use another web interface", isOn: $usesFolder)
                    if usesFolder { FolderField(title: "Its folder", path: $folder, placeholder: "Choose a folder") }
                    DisclosureGroup("Extra headers") { LinesEditor(text: $headers).frame(height: 60) }
                }
            }
            SettingsSection("Dynamic DNS") {
                Toggle("Keep a name pointed at this Mac", isOn: $usesDynamicDNS)
                if usesDynamicDNS {
                    Picker("Service", selection: $dynamicDNSService) {
                        ForEach(DynamicDNS.services.indices, id: \.self) { Text(DynamicDNS.services[$0].0).tag($0) }
                    }
                    TextField("Name", text: $dynamicDNSHost, prompt: Text("home.example.net"))
                    TextField("User name", text: $dynamicDNSUser)
                    KeychainField(title: "Password", item: DynamicDNS.passwordItem)
                }
            }
            SettingsSection("Built-in Tracker") {
                Toggle("Run a tracker on this Mac", isOn: $trackerEnabled)
                if trackerEnabled {
                    NumberField("Port", value: $trackerPort, in: 1...65535)
                    LabeledContent("Address for torrents") { Text("http://<this Mac>:\(String(trackerPort))/announce").textSelection(.enabled) }
                }
            }
        }
        .onAppear { hasKey = Keychain.password(WebInterface.apiKeyItem) != nil }
    }

    private func setKey(_ key: String?) {
        Keychain.setPassword(key ?? "", for: WebInterface.apiKeyItem)
        newKey = key
        hasKey = key != nil
    }
}

#Preview {
    WebSettingsView()
        .environment(AppModel())
        .frame(width: 700, height: 560)
}
