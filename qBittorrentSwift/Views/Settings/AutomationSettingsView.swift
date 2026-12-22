import SwiftUI

struct AutomationSettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("runOnAddedEnabled") private var runOnAddedEnabled = false
    @AppStorage("runOnAdded") private var runOnAdded = ""
    @AppStorage("runOnFinishedEnabled") private var runOnFinishedEnabled = false
    @AppStorage("runOnFinished") private var runOnFinished = ""
    @AppStorage("mailEnabled") private var mailEnabled = false
    @AppStorage("mailFrom") private var mailFrom = ""
    @AppStorage("mailTo") private var mailTo = ""
    @AppStorage("mailServer") private var mailServer = ""
    @AppStorage("mailSSL") private var mailSSL = true
    @AppStorage("mailLogin") private var mailLogin = false
    @AppStorage("mailUser") private var mailUser = ""
    @State private var folders = WatchedFolder.all
    @State private var mailResult: String?

    var body: some View {
        Form {
            Section {
                ForEach($folders) { $folder in
                    DisclosureGroup((folder.path as NSString).abbreviatingWithTildeInPath) {
                        Toggle("Look in the folders inside it too", isOn: $folder.isRecursive)
                        FolderField(title: "Save to", path: $folder.savePath, placeholder: "As in Downloads")
                        Picker("Category", selection: $folder.category) {
                            Text("As in Downloads").tag("")
                            ForEach(model.categoryNames, id: \.self) { CategoryLabel(name: $0).tag($0) }
                        }
                        Button("Stop Watching", role: .destructive) { folders.removeAll { $0.path == folder.path } }
                    }
                }
                Button("Watch a Folder…", action: addFolder)
            } header: { Text("Watched Folders") } footer: {
                Text("Torrent files put in these folders are added by themselves, then moved to the Trash.")
            }
            .onChange(of: folders) { WatchedFolder.all = folders }

            Section {
                Toggle("When a torrent is added", isOn: $runOnAddedEnabled)
                if runOnAddedEnabled { TextField("Command", text: $runOnAdded, prompt: Text("/path/to/program \"%N\"")) }
                Toggle("When a download finishes", isOn: $runOnFinishedEnabled)
                if runOnFinishedEnabled { TextField("Command", text: $runOnFinished, prompt: Text("/path/to/program \"%F\"")) }
                if runOnAddedEnabled || runOnFinishedEnabled {
                    DisclosureGroup("What can be filled in") {
                        ForEach(Automation.placeholders, id: \.0) { code, meaning in
                            LabeledContent(meaning) { Text(code).monospaced() }
                        }
                    }
                }
            } header: { Text("Run a Program") } footer: {
                if runOnAddedEnabled || runOnFinishedEnabled { Text("The program is started directly, not in a shell, so ; | > and $ have no special meaning.") }
            }

            Section("Email When a Download Finishes") {
                Toggle("Send an email", isOn: $mailEnabled)
                if mailEnabled {
                    TextField("From", text: $mailFrom)
                    TextField("To", text: $mailTo)
                    TextField("Server", text: $mailServer, prompt: Text("smtp.example.com:465"))
                    Toggle("Use SSL", isOn: $mailSSL)
                    Toggle("Sign in", isOn: $mailLogin)
                    if mailLogin {
                        TextField("User name", text: $mailUser)
                        KeychainField(title: "Password", item: Mailer.passwordItem)
                    }
                    HStack {
                        Button("Send a Test") {
                            mailResult = "Sending…"
                            Mailer.send(subject: "Test from SwiftTorrent", body: "Email works.\n") { mailResult = $0 ?? "Sent." }
                        }
                        if let mailResult { Text(mailResult).foregroundStyle(.secondary).lineLimit(3) }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Watch"
        guard panel.runModal() == .OK, let path = panel.url?.path, !folders.contains(where: { $0.path == path }) else { return }
        folders.append(WatchedFolder(path: path))
    }
}

#Preview {
    AutomationSettingsView()
        .environment(AppModel())
        .frame(width: 700, height: 560)
}
