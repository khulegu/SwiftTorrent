import SwiftUI

/// libtorrent's finer settings. Each shows its default until it is changed.
struct AdvancedSettingsView: View {
    @State private var showsCookies = false
    @AppStorage("recheckOnCompletion") private var recheckOnCompletion = false
    @AppStorage("showPeerCountries") private var showPeerCountries = false
    @AppStorage("pythonPath") private var pythonPath = ""
    @AppStorage("logFileEnabled") private var logFileEnabled = true
    @AppStorage("logFileKiB") private var logFileKiB = 1024
    /// Makes every row read its value again.
    @State private var resets = 0

    var body: some View {
        Form {
            Section("SwiftTorrent") {
                Toggle("Check files again when a download finishes", isOn: $recheckOnCompletion)
                Toggle(isOn: $showPeerCountries) {
                    Text("Show the countries of peers")
                    Text("Downloads a list from db-ip.com once a month. Peer addresses are looked up on this Mac.")
                }
                FolderField(title: "Python for search", path: $pythonPath, placeholder: SearchStore.python ?? "Not found", choosesFile: true)
                Toggle("Keep a log file", isOn: $logFileEnabled)
                if logFileEnabled { NumberField("Start a new one after", value: $logFileKiB, in: 1...102_400, unit: "KiB") }
                Button("Cookies…") { showsCookies = true }
            }
            ForEach(AdvancedSetting.groups, id: \.title) { group in
                Section(group.title) { ForEach(group.settings) { AdvancedRow(setting: $0) } }
            }
            .id(resets)
            Section {
                Button("Go Back to the Defaults") {
                    AdvancedSetting.all.forEach { UserDefaults.standard.removeObject(forKey: $0.key) }
                    resets += 1
                }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showsCookies) { CookiesSheet() }
    }
}

private struct AdvancedRow: View {
    let setting: AdvancedSetting
    @State private var number = 0
    @State private var isOn = false
    @State private var text = ""

    var body: some View {
        Group {
            switch setting.kind {
            case .toggle: Toggle(setting.label, isOn: $isOn).onChange(of: isOn) { store(isOn) }
            case .number(let range, let unit): NumberField(setting.label, value: $number, in: range, unit: unit).onChange(of: number) { store(number) }
            case .choice(let options):
                Picker(setting.label, selection: $number) { ForEach(options, id: \.0) { Text($0.1).tag($0.0) } }.onChange(of: number) { store(number) }
            case .text: TextField(setting.label, text: $text).onChange(of: text) { store(text) }
            }
        }
        .onAppear {
            let value = setting.stored ?? setting.defaultValue
            number = value as? Int ?? 0
            isOn = value as? Bool ?? false
            text = value as? String ?? ""
        }
    }

    /// The default isn't written down, so a better one in a later version is used.
    private func store<Value: Equatable>(_ value: Value) {
        if setting.stored == nil, setting.defaultValue as? Value == value { return }
        if setting.defaultValue as? Value == value { UserDefaults.standard.removeObject(forKey: setting.key) } else { UserDefaults.standard.set(value, forKey: setting.key) }
    }
}

/// Cookies sent when torrent files and feeds are downloaded, for sites that need a sign-in.
private struct CookiesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var cookies: [HTTPCookie] = []
    @State private var selection = Set<String>()
    @State private var domain = ""
    @State private var name = ""
    @State private var value = ""

    private static func id(_ cookie: HTTPCookie) -> String { [cookie.domain, cookie.path, cookie.name].joined(separator: "|") }
    private struct Row: Identifiable { var cookie: HTTPCookie; var id: String }

    var body: some View {
        DialogFrame("Cookies", note: "Sent when torrent files and feeds are downloaded from sites that need them.", width: 460) {
            List(cookies.map { Row(cookie: $0, id: Self.id($0)) }, selection: $selection) { CookieRow(cookie: $0.cookie) }
                .dialogList()
                .frame(height: 210)
                .overlay { if cookies.isEmpty { Text("No cookies yet").foregroundStyle(.secondary) } }
            HStack {
                TextField("Site", text: $domain, prompt: Text("Site"))
                TextField("Name", text: $name, prompt: Text("Name"))
                TextField("Value", text: $value, prompt: Text("Value"))
                Button("Add", action: add).disabled(domain.isEmpty || name.isEmpty)
            }
            .labelsHidden()
        } extra: {
            Button("Remove") {
                cookies.filter { selection.contains(Self.id($0)) }.forEach(HTTPCookieStorage.shared.deleteCookie)
                load()
            }
            .disabled(selection.isEmpty)
        } buttons: {
            CloseButton { dismiss() }
        }
        .onAppear(perform: load)
    }

    private func load() { cookies = (HTTPCookieStorage.shared.cookies ?? []).sorted { ($0.domain, $0.name) < ($1.domain, $1.name) } }

    private func add() {
        // Kept for a year: without an end date it would be gone at the next launch.
        let cookie = HTTPCookie(properties: [.domain: domain, .path: "/", .name: name, .value: value, .expires: Date.now.addingTimeInterval(365 * 86400)])
        cookie.map(HTTPCookieStorage.shared.setCookie)
        name = ""
        value = ""
        load()
    }
}

/// The value is a kind of password, so it only shows under the pointer.
private struct CookieRow: View {
    let cookie: HTTPCookie
    @State private var isUnderPointer = false

    var body: some View {
        HStack {
            TwoLines(name: cookie.domain, detail: "\(cookie.name), \(cookie.expiresDate.map { "until \(Format.date($0))" } ?? "until you quit")")
            Spacer(minLength: 12)
            Text(isUnderPointer ? cookie.value : "••••••••").font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).frame(maxWidth: 170, alignment: .trailing)
        }
        .contentShape(.rect)
        .onHover { isUnderPointer = $0 }
    }
}

#Preview {
    AdvancedSettingsView()
        .frame(width: 700, height: 560)
}

#if DEBUG
#Preview("Cookies") { CookiesSheet() }
#endif
