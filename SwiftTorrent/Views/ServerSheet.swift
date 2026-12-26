import SwiftUI

/// Adds a server or changes one. The computer is the main thing: its picture, its name and how it
/// is doing. It signs in before it saves, so mistakes show up here, next to what has to change.
struct ServerSheet: View {
    @Environment(Servers.self) private var servers
    @Environment(\.dismiss) private var dismiss
    @State var server: RemoteServer
    /// Whether the main window changes to it afterwards.
    var showsAfterwards = true
    @State private var secret = ""
    /// What the way in was when the dialog opened, to know if there is anything to try.
    @State private var opened: Access?
    /// How it went, here or at the last check.
    @State private var result: ServerChecks.Result?
    /// A new server that has just answered. It stays on the screen for its picture and its name.
    @State private var isDone = false
    @State private var attempt: Task<Void, Never>?
    @State private var asksToRemove = false
    @State private var showsHelp = false
    @FocusState private var focus: Field?

    private enum Field { case address, name, user, secret }

    private struct Access: Equatable {
        var address: String, user: String, usesAPIKey: Bool, secret: String
    }

    private var access: Access { Access(address: server.address, user: server.user, usesAPIKey: server.usesAPIKey, secret: secret) }
    private var isNew: Bool { !servers.list.contains { $0.id == server.id } }
    private var problem: RemoteError? { if case .failed(let error) = result { error } else { nil } }
    private var certificate: String? { if case .untrustedCertificate(let fingerprint) = problem { fingerprint } else { nil } }

    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 4) {
                KindButton(server: $server)
                TextField("Name", text: $server.name, prompt: Text(server.url?.host() ?? "Name (optional)"))
                    .textFieldStyle(.plain).font(.title2.weight(.semibold)).multilineTextAlignment(.center)
                    .focused($focus, equals: .name).accessibilityLabel("Name")
                    .padding(.horizontal, 30).padding(.top, 6)
                ServerStatus(result: result, kind: server.kind, isShort: true) { Text("SwiftTorrent finds out what kind of computer it is.") }
                    .font(.callout).foregroundStyle(.secondary)
            }
            .padding(.bottom, 4)

            Group {
                FieldBox {
                    FieldRow(title: "Address") {
                        TextField("Address", text: $server.address, prompt: Text(verbatim: "192.168.1.20:8080")).focused($focus, equals: .address)
                    }
                    if let problem, !problem.isAboutSignIn, certificate == nil { ProblemText(text: problem.localizedDescription) }
                }
                if server.isUnprotected {
                    DialogWarning(text: "This address uses http over the internet, so others on the way can read the password. Use https if the server has it.") { EmptyView() }
                }
                if let certificate { CertificateBox(fingerprint: certificate) } else { signIn }
            }
            .disabled(attempt != nil)

            if isNew, !isDone, problem?.isAboutSignIn != true, certificate == nil { help }
            buttons.padding(.top, 4)
        }
        .padding(20)
        .frame(width: 400)
        .onAppear(perform: open)
        .onChange(of: access) { if access != opened { result = nil; isDone = false } }
        .sheet(isPresented: $asksToRemove) { RemoveServerDialog(server: server) { dismiss() } }
    }

    private var signIn: some View {
        FieldBox {
            FieldRow(title: "Sign in with") {
                Picker("Sign in with", selection: $server.usesAPIKey) {
                    Text("Password").tag(false)
                    Text("API Key").tag(true)
                }
                .pickerStyle(.segmented).fixedSize().frame(maxWidth: .infinity, alignment: .trailing)
            }
            Divider()
            if server.usesAPIKey {
                FieldRow(title: "API key", isWrong: problem?.isAboutSignIn == true) {
                    SecureField("API key", text: $secret, prompt: Text("qBittorrent 5.2 or later")).focused($focus, equals: .secret)
                }
            } else {
                FieldRow(title: "User name") {
                    TextField("User name", text: $server.user, prompt: Text(verbatim: "admin")).focused($focus, equals: .user)
                }
                Divider()
                FieldRow(title: "Password", isWrong: problem?.isAboutSignIn == true) {
                    SecureField("Password", text: $secret, prompt: Text("Kept in your keychain")).focused($focus, equals: .secret)
                }
            }
            if let problem, problem.isAboutSignIn { ProblemText(text: problem.localizedDescription) }
        }
    }

    private var help: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button("Where do I find the address?") { showsHelp.toggle() }
                .buttonStyle(.link)
                .accessibilityValue(showsHelp ? "Open" : "Closed")
            if showsHelp { AddressHelp() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var buttons: some View {
        HStack {
            if !isNew { Button("Remove…") { asksToRemove = true } }
            if problem != nil, certificate == nil, server.url != nil { Button("Save Anyway") { save(); dismiss() } }
            Spacer(minLength: 8)
            if isDone {
                CloseButton { save(); dismiss() }
            } else {
                CancelButton { attempt?.cancel(); dismiss() }
                Group {
                    if let certificate {
                        Button("Trust and Connect") { server.trustedCertificate = certificate; connect() }
                    } else {
                        Button(isNew ? "Connect" : "Save") { if !isNew, access == opened, problem == nil { save(); dismiss() } else { connect() } }
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(server.url == nil || attempt != nil)
            }
        }
    }

    private func open() {
        guard opened == nil else { return }
        secret = Keychain.password(server.keychainItem) ?? ""
        opened = access
        if !isNew { result = servers.result(server) }
        focus = problem?.isAboutSignIn == true ? .secret : isNew ? .address : nil
    }

    private func connect() {
        result = .checking
        let server = server, secret = secret, isNew = isNew
        attempt = Task {
            let engine = RemoteEngine(server: server, secret: secret, parser: MockTorrentEngine())
            defer { engine.stop(); attempt = nil }
            do {
                try await engine.connect()
                guard !Task.isCancelled else { return }
                self.server.foundKind = engine.kind ?? knownKind
                result = .connected(engine.version)
                if isNew { isDone = true; focus = nil } else { save(); dismiss() }
            } catch {
                guard !Task.isCancelled else { return }
                let error = error as? RemoteError ?? .notQBittorrent
                result = .failed(error)
                focus = error.isAboutSignIn ? .secret : .address
            }
        }
    }

    /// What was found at this address before. Another address may be another computer.
    private var knownKind: RemoteKind? { servers.list.first { $0.id == server.id && $0.address == server.address }?.foundKind }

    private func save() {
        if !isDone, problem != nil { server.foundKind = knownKind }
        servers.save(server, secret: secret, shows: showsAfterwards)
        if let result { ServerChecks.shared.note(server, result) }
    }
}

private extension RemoteError {
    var isAboutSignIn: Bool { [.wrongPassword, .wrongKey, .needsSignIn].contains(self) }
}

// MARK: - Its parts

/// The picture of the computer. It is found by itself, and a click chooses another one.
private struct KindButton: View {
    @Binding var server: RemoteServer
    @State private var isChoosing = false

    var body: some View {
        Button { isChoosing = true } label: {
            Image(systemName: server.symbol)
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(server.kind == nil ? .secondary : .primary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 84, height: 84)
                .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 22))
                .contentShape(.rect(cornerRadius: 22))
        }
        .buttonStyle(.plain)
        .animation(.default, value: server.symbol)
        .help("Choose the kind of computer")
        .accessibilityLabel("Kind of computer")
        .accessibilityValue(server.kind?.label ?? "Not known yet")
        .popover(isPresented: $isChoosing, arrowEdge: .bottom) {
            VStack(spacing: 8) {
                HStack(spacing: 2) { ForEach(RemoteKind.allCases) { choice($0) } }
                if server.chosenKind != nil {
                    Button("Choose Automatically") { server.chosenKind = nil; isChoosing = false }.controlSize(.small)
                }
            }
            .padding(10)
        }
    }

    private func choice(_ kind: RemoteKind) -> some View {
        Button { server.chosenKind = kind; isChoosing = false } label: {
            VStack(spacing: 6) {
                Image(systemName: kind.symbol).font(.system(size: 20)).frame(height: 26)
                Text(kind.shortLabel).font(.caption)
            }
            .frame(width: 70, height: 58)
            .background(server.kind == kind ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 9))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(kind.label)
        .accessibilityAddTraits(server.kind == kind ? .isSelected : [])
    }
}

/// How a server is doing, in one line with a coloured dot.
struct ServerStatus<Nothing: View>: View {
    let result: ServerChecks.Result?
    let kind: RemoteKind?
    /// For the dialog, where the whole reason is next to the field.
    var isShort = false
    @ViewBuilder let nothing: Nothing

    var body: some View {
        switch result {
        case nil: nothing
        case .checking: line("Connecting…", QB.lock)
        case .connected(let version): line(version.isEmpty ? "Connected" : ["Connected, qBittorrent \(version)", kind?.place].compactMap(\.self).joined(separator: " "), QB.downloading)
        case .failed(let error): line(isShort ? short(error) : error.localizedDescription, isShort && isAboutCertificate(error) ? QB.lock : QB.error)
        }
    }

    private func isAboutCertificate(_ error: RemoteError) -> Bool { if case .untrustedCertificate = error { true } else { false } }

    private func short(_ error: RemoteError) -> String {
        switch error {
        case .wrongPassword, .wrongKey, .needsSignIn: "It answers, but the sign-in failed"
        case .untrustedCertificate: "Its certificate isn\u{2019}t known"
        case .badAddress, .unreachable: "No answer"
        default: "It answers, but something is wrong"
        }
    }

    private func line(_ text: String, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct FieldBox<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .textFieldStyle(.plain).labelsHidden()
            .padding(.horizontal, 12)
            .background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 11))
    }
}

/// A title on the left and what is typed on the right, as in the settings.
private struct FieldRow<Input: View>: View {
    let title: String
    var isWrong = false
    @ViewBuilder let input: Input

    var body: some View {
        HStack(spacing: 10) {
            Text(title).accessibilityHidden(true)
            input.multilineTextAlignment(.trailing).accessibilityLabel(title)
                .padding(.horizontal, isWrong ? 7 : 0).padding(.vertical, 5)
                .overlay { if isWrong { RoundedRectangle(cornerRadius: 6).strokeBorder(QB.error, lineWidth: 1.5) } }
        }
        .frame(minHeight: 38)
    }
}

/// Under the field it is about. On the left, because macOS puts its Passwords button on the right.
private struct ProblemText: View {
    let text: String
    var body: some View {
        Text(text).font(.callout).foregroundStyle(QB.error)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 2).padding(.bottom, 10)
    }
}

private struct CertificateBox: View {
    let fingerprint: String

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Is this your server?").font(.headline)
            Text("It made its own certificate. That is normal at home. Compare this SHA-256 fingerprint with the one on the server before you trust it.")
                .font(.callout).foregroundStyle(.secondary)
            Text(fingerprint).font(.caption.monospaced()).textSelection(.enabled)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(13)
        .background(QB.lock.opacity(0.15), in: .rect(cornerRadius: 11))
    }
}

/// The page in qBittorrent's options where the address comes from, as a small picture.
private struct AddressHelp: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("In qBittorrent on that computer").font(.headline)
            Text("Tools > Options > Web UI").foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.square.fill").foregroundStyle(.blue)
                    Text("Web User Interface (Remote control)")
                }
                HStack(spacing: 6) {
                    Text("IP address:")
                    value("*")
                    Text("Port:").padding(.leading, 6)
                    value("8080").overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(.blue, lineWidth: 2).padding(-2) }
                }
            }
            .foregroundStyle(.black)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(white: 0.95), in: .rect(cornerRadius: 6))
            .accessibilityElement(children: .combine)
            Text("The address is the name or IP of that computer, and this port: **192.168.1.20:8080**").foregroundStyle(.secondary)
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
        .padding(12)
        .background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 11))
    }

    private func value(_ text: String) -> some View {
        Text(verbatim: text).padding(.horizontal, 9).padding(.vertical, 1).background(.white).border(.black.opacity(0.2))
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

#Preview("New") {
    ServerSheet(server: RemoteServer())
        .environment(Servers(local: AppModel()))
}

#Preview("Over the internet") {
    ServerSheet(server: RemoteServer(name: "Home", address: "http://203.0.113.7:8080", user: "admin"))
        .environment(Servers(local: AppModel()))
}
