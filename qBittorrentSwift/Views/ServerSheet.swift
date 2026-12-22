import SwiftUI

/// Adds a server or changes one. It signs in before it saves, so mistakes show up here.
struct ServerSheet: View {
    @Environment(Servers.self) private var servers
    @Environment(\.dismiss) private var dismiss
    @State var server: RemoteServer
    @State private var secret = ""
    @State private var problem: RemoteError?
    @State private var attempt: Task<Void, Never>?
    @State private var asksToRemove = false
    @FocusState private var isTypingSecret: Bool

    private var isNew: Bool { !servers.list.contains { $0.id == server.id } }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Address", text: $server.address, prompt: Text("192.168.1.20:8080 or https://example.com"))
                    TextField("Name", text: $server.name, prompt: Text(server.url?.host() ?? "Optional"))
                } header: {
                    Text(isNew ? "Control a qBittorrent Server" : "Edit Server")
                } footer: {
                    Text("On the server, turn on the Web UI in qBittorrent\u{2019}s options. The address and the port are there too.")
                        .foregroundStyle(.secondary)
                }
                Section {
                    Picker("Sign in with", selection: $server.usesAPIKey) {
                        Text("User name and password").tag(false)
                        Text("API key").tag(true)
                    }
                    if server.usesAPIKey {
                        SecureField("API key", text: $secret, prompt: Text("From qBittorrent 5.2 or later")).focused($isTypingSecret)
                    } else {
                        TextField("User name", text: $server.user, prompt: Text("admin"))
                        SecureField("Password", text: $secret, prompt: Text("Kept in your keychain")).focused($isTypingSecret)
                    }
                    if server.isUnprotected {
                        Label("This address uses http over the internet, so others on the way can read the password. Use https if the server has it.", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(QB.lock).font(.callout)
                    }
                }
                if let problem { ProblemSection(problem: problem) { trust($0) } }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                if !isNew { Button("Remove Server…", role: .destructive) { asksToRemove = true } }
                if attempt != nil {
                    ProgressView().controlSize(.small)
                    Text("Connecting…").foregroundStyle(.secondary)
                }
                Spacer()
                if problem != nil, server.url != nil { Button("Save Anyway") { save() } }
                Button("Cancel", role: .cancel) { attempt?.cancel(); dismiss() }.keyboardShortcut(.cancelAction)
                Button("Connect") { connect() }.keyboardShortcut(.defaultAction).disabled(server.url == nil || attempt != nil)
            }
            .padding(20)
        }
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { secret = Keychain.password(server.keychainItem) ?? "" }
        .confirmationDialog("Remove \u{201C}\(server.displayName)\u{201D}?", isPresented: $asksToRemove) {
            Button("Remove Server", role: .destructive) { servers.remove(server); dismiss() }
        } message: {
            Text("Its torrents stay on the server. Only the address and the password are forgotten here.")
        }
    }

    private func connect() {
        problem = nil
        let server = server, secret = secret   // as they are now, whatever is typed meanwhile
        attempt = Task {
            let engine = RemoteEngine(server: server, secret: secret, parser: MockTorrentEngine())
            defer { engine.stop(); attempt = nil }
            do {
                try await engine.connect()
                guard !Task.isCancelled else { return }
                servers.save(server, secret: secret)
                dismiss()
            } catch {
                guard !Task.isCancelled else { return }
                problem = error as? RemoteError ?? .notQBittorrent
                if [.wrongPassword, .wrongKey, .needsSignIn].contains(problem) { isTypingSecret = true }
            }
        }
    }

    private func trust(_ fingerprint: String) {
        server.trustedCertificate = fingerprint
        connect()
    }

    private func save() {
        servers.save(server, secret: secret)
        dismiss()
    }
}

private struct ProblemSection: View {
    let problem: RemoteError
    let trust: (String) -> Void

    var body: some View {
        Section {
            Label(problem.localizedDescription, systemImage: "xmark.octagon.fill").foregroundStyle(QB.error)
            if case .untrustedCertificate(let fingerprint) = problem {
                VStack(alignment: .leading, spacing: 6) {
                    Text("That is normal for a server that made its own. Compare this SHA-256 fingerprint with the one on the server before you trust it.")
                    Text(fingerprint).font(.caption.monospaced()).textSelection(.enabled).foregroundStyle(.secondary)
                    Button("Trust This Certificate") { trust(fingerprint) }
                }
            }
        }
    }
}

/// This Mac and the servers, with a check at the one on screen. For the sidebar and the menu bar.
struct ServerChoices: View {
    let servers: Servers
    var isMenuBar = false
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let current = servers.currentServer
        Toggle(isOn: Binding(get: { current == nil }, set: { _ in if current != nil { servers.show(nil) }; showWindow() })) { Label("This Mac", systemImage: "laptopcomputer") }
            .keyboardShortcut(shortcut(0))
        ForEach(Array(servers.list.enumerated()), id: \.element.id) { index, server in
            Toggle(isOn: Binding(get: { current?.id == server.id }, set: { _ in if current?.id != server.id { servers.show(server) }; showWindow() })) {
                Label(server.displayName, systemImage: "server.rack")
            }
            .keyboardShortcut(shortcut(index + 1))
        }
        Divider()
        Button("Add Server…", systemImage: "plus") { servers.add(); showWindow() }
        if !servers.list.isEmpty {
            Menu("Edit Server", systemImage: "pencil") {
                ForEach(servers.list) { server in Button("\(server.displayName)…") { servers.draft = server; showWindow() } }
            }
        }
        if let address = current?.url { Link(destination: address) { Label("Open Web Page", systemImage: "globe") } }
    }

    /// The window may be closed or in the Dock when the choice comes from the menu bar.
    private func showWindow() { openWindow(id: qBittorrentSwiftApp.mainWindow) }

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
                Image(systemName: model.isRemote ? "server.rack" : "laptopcomputer").foregroundStyle(.secondary).frame(width: 18)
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
        Button("Edit Server…") { servers.draft = model.remote?.server }
    }
}

#Preview("Server") {
    ServerSheet(server: RemoteServer(name: "Home", address: "http://203.0.113.7:8080", user: "admin"))
        .environment(Servers(local: AppModel()))
}
