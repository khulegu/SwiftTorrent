import SwiftUI

/// Adds a server or changes one. It signs in before it saves, so mistakes show up here.
struct ServerSheet: View {
    @Environment(Servers.self) private var servers
    @Environment(\.dismiss) private var dismiss
    @State var server: RemoteServer
    /// Whether the main window changes to it afterwards.
    var showsAfterwards = true
    @State private var secret = ""
    @State private var problem: RemoteError?
    @State private var attempt: Task<Void, Never>?
    @State private var asksToRemove = false
    @FocusState private var isTypingSecret: Bool

    private var isNew: Bool { !servers.list.contains { $0.id == server.id } }

    /// A certificate has its own box, with a button.
    private var isAboutPassword: Bool { [.wrongPassword, .wrongKey, .needsSignIn].contains(problem) }

    var body: some View {
        DialogFrame(isNew ? "Control a qBittorrent server" : "Edit server",
                    note: "Turn on the Web UI in that qBittorrent\u{2019}s options. The address and the port are there too.", width: 440) {
            Form {
                TextField("Address", text: $server.address, prompt: Text("192.168.1.20:8080"))
                if let problem, !isAboutPassword, certificate == nil { ProblemText(text: problem.localizedDescription) }
                TextField("Name", text: $server.name, prompt: Text(server.url?.host() ?? "Optional"))
                Picker("Computer", selection: $server.chosenKind) {
                    Text(server.foundKind.map { "Automatic (\($0.label))" } ?? "Automatic").tag(RemoteKind?.none)
                    Divider()
                    ForEach(RemoteKind.allCases) { Label($0.label, systemImage: $0.symbol).tag(RemoteKind?.some($0)) }
                }
                .fixedSize()
                Picker("Sign in with", selection: $server.usesAPIKey) {
                    Text("User name and password").tag(false)
                    Text("API key").tag(true)
                }
                .fixedSize()
                if server.usesAPIKey {
                    SecureField("API key", text: $secret, prompt: Text("From qBittorrent 5.2 or later")).focused($isTypingSecret)
                } else {
                    TextField("User name", text: $server.user, prompt: Text("admin"))
                    SecureField("Password", text: $secret, prompt: Text("Kept in your keychain")).focused($isTypingSecret)
                }
                if let problem, isAboutPassword { ProblemText(text: problem.localizedDescription) }
            }
            .formStyle(.columns)
            if server.isUnprotected {
                DialogWarning(text: "This address uses http over the internet, so others on the way can read the password. Use https if the server has it.") { EmptyView() }
            }
            if let certificate {
                DialogWarning(text: "This server made its own certificate. That is normal at home. Compare its SHA-256 fingerprint with the one on the server before you trust it.") {
                    Button("Trust") { trust(certificate) }
                }
                Text(certificate).font(.caption.monospaced()).textSelection(.enabled).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        } extra: {
            if attempt != nil {
                ProgressView().controlSize(.small)
                Text("Connecting…").foregroundStyle(.secondary)
            } else if !isNew {
                Button("Remove…") { asksToRemove = true }
            }
        } buttons: {
            if problem != nil, server.url != nil { Button("Save Anyway") { save() } }
            CancelButton { attempt?.cancel(); dismiss() }
            Button("Connect") { connect() }.keyboardShortcut(.defaultAction).disabled(server.url == nil || attempt != nil)
        }
        .onAppear { secret = Keychain.password(server.keychainItem) ?? "" }
        .sheet(isPresented: $asksToRemove) {
            RemoveServerDialog(server: server) { dismiss() }
        }
    }

    private var certificate: String? { if case .untrustedCertificate(let fingerprint) = problem { fingerprint } else { nil } }

    private func connect() {
        problem = nil
        let server = server, secret = secret   // as they are now, whatever is typed meanwhile
        attempt = Task {
            let engine = RemoteEngine(server: server, secret: secret, parser: MockTorrentEngine())
            defer { engine.stop(); attempt = nil }
            do {
                try await engine.connect()
                guard !Task.isCancelled else { return }
                var server = server
                server.foundKind = engine.kind ?? knownKind
                servers.save(server, secret: secret, shows: showsAfterwards)
                ServerChecks.shared.note(server, .connected(engine.version))
                dismiss()
            } catch {
                guard !Task.isCancelled else { return }
                problem = error as? RemoteError ?? .notQBittorrent
                if isAboutPassword { isTypingSecret = true }
            }
        }
    }

    /// What was found at this address before. Another address may be another computer.
    private var knownKind: RemoteKind? { servers.list.first { $0.id == server.id && $0.address == server.address }?.foundKind }

    private func trust(_ fingerprint: String) {
        server.trustedCertificate = fingerprint
        connect()
    }

    private func save() {
        server.foundKind = knownKind
        servers.save(server, secret: secret, shows: showsAfterwards)
        if let problem { ServerChecks.shared.note(server, .failed(problem)) }
        dismiss()
    }
}

struct RemoveServerDialog: View {
    @Environment(Servers.self) private var servers
    @Environment(\.dismiss) private var dismiss
    let server: RemoteServer
    var onRemove: () -> Void = {}

    var body: some View {
        DialogFrame("Remove \u{201C}\(server.displayName)\u{201D}?") {
            Text("Its torrents stay on the server. Only the address and the password are forgotten here.").fixedSize(horizontal: false, vertical: true)
        } buttons: {
            CancelButton { dismiss() }
            Button("Remove", role: .destructive) { servers.remove(server); dismiss(); onRemove() }.tint(.red)
        }
    }
}

/// Under the field it is about.
private struct ProblemText: View {
    let text: String
    var body: some View { Text(text).font(.callout).foregroundStyle(QB.error).fixedSize(horizontal: false, vertical: true) }
}

/// This Mac and the servers, with a check at the one on screen. For the sidebar and the menu bar.
struct ServerChoices: View {
    let servers: Servers
    var isMenuBar = false
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let current = servers.currentServer
        Toggle(isOn: Binding(get: { current == nil }, set: { _ in if current != nil { servers.show(nil) }; showWindow() })) { Label("This Mac", systemImage: "laptopcomputer") }
            .keyboardShortcut(shortcut(0))
        ForEach(Array(servers.list.enumerated()), id: \.element.id) { index, server in
            Toggle(isOn: Binding(get: { current?.id == server.id }, set: { _ in if current?.id != server.id { servers.show(server) }; showWindow() })) {
                Label(server.displayName, systemImage: server.symbol)
            }
            .keyboardShortcut(shortcut(index + 1))
        }
        Divider()
        Button("Add Server…", systemImage: "plus") { servers.add(); showWindow() }
        if !servers.list.isEmpty {
            Button("Manage Servers…", systemImage: "slider.horizontal.3") { SettingsNavigator.shared.open(.servers); NSApp.activate(); openSettings() }
        }
        if let address = current?.url { Link(destination: address) { Label("Open Web Page", systemImage: "globe") } }
    }

    /// The window may be closed or in the Dock when the choice comes from the menu bar.
    private func showWindow() { Setup.shared.finish(); openWindow(id: qBittorrentSwiftApp.mainWindow) }

    private func shortcut(_ index: Int) -> KeyboardShortcut? {
        isMenuBar && index < 9 ? KeyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.command, .control]) : nil
    }
}

/// At the top of the sidebar: whose torrents these are.
struct ServerPicker: View {
    @Environment(Servers.self) private var servers
    @Environment(AppModel.self) private var model

    var body: some View {
        Menu {
            ServerChoices(servers: servers)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: model.isRemote ? servers.currentServer?.symbol ?? "server.rack" : "laptopcomputer").foregroundStyle(.secondary).frame(width: 18)
                Text(model.remote?.server.displayName ?? "This Mac").fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                if model.isRemote {
                    Circle().fill(tint).frame(width: 7, height: 7).accessibilityLabel(status)
                }
                Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(.rect)
            .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 7))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help(model.isRemote ? status : "The torrents on this Mac. Click to control a qBittorrent on another computer.")
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
    }

    private var tint: Color {
        switch model.connection {
        case .connected: QB.downloading
        case .connecting: QB.lock
        case .failed: QB.error
        }
    }

    private var status: String {
        switch model.connection {
        case .connected: "Connected, qBittorrent \(model.remote?.version ?? "")"
        case .connecting: "Connecting…"
        case .failed(let error): "Not connected. \(error.localizedDescription)"
        }
    }
}

/// Above the list, when the torrents in it may be out of date.
struct ConnectionBanner: View {
    @Environment(Servers.self) private var servers
    @Environment(AppModel.self) private var model

    var body: some View {
        if case .failed(let error) = model.connection, !model.torrents.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "wifi.exclamationmark").foregroundStyle(QB.error)
                Text("Not connected, so this may be out of date. \(error.localizedDescription)").lineLimit(2)
                Spacer()
                ConnectionButtons(error: error)
            }
            .font(.callout)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.bar)
            .overlay(alignment: .bottom) { Divider() }
        }
    }
}

struct ConnectionButtons: View {
    @Environment(Servers.self) private var servers
    @Environment(AppModel.self) private var model
    let error: RemoteError

    var body: some View {
        Button("Try Again") { model.remote?.reconnect() }
        Button("Edit Server…") { servers.draft = servers.currentServer }
    }
}

#Preview("Server") {
    ServerSheet(server: RemoteServer(name: "Home", address: "http://203.0.113.7:8080", user: "admin"))
        .environment(Servers(local: AppModel()))
}
