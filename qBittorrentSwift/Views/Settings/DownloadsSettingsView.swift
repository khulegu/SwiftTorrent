import SwiftUI
import AppKit

struct DownloadsSettingsView: View {
    @AppStorage("downloadPath") private var downloadPath = ""
    @AppStorage("addStopped") private var addStopped = false
    @AppStorage("preallocate") private var preallocate = false
    @AppStorage("defaultContentLayout") private var defaultContentLayout = 0

    var body: some View {
        Form {
            Section("Saving Management") {
                HStack(spacing: 8) {
                    Text("Default save path:")
                    Text(effectivePath)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button("Change…") { chooseFolder() }
                }
            }

            Section("When adding a torrent") {
                Picker("Torrent content layout:", selection: $defaultContentLayout) {
                    ForEach(TorrentContentLayout.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Toggle("Do not start the download automatically", isOn: $addStopped)
                Toggle("Pre-allocate disk space for all files", isOn: $preallocate)
                Text("These set the defaults in the Add Torrent dialog.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var effectivePath: String {
        downloadPath.isEmpty ? TorrentSettings.downloadPath : downloadPath
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = URL(fileURLWithPath: effectivePath)
        if panel.runModal() == .OK, let url = panel.url { downloadPath = url.path }
    }
}

#Preview {
    DownloadsSettingsView()
        .frame(width: 540, height: 440)
}
