import SwiftUI

struct DownloadsSettingsView: View {
    @AppStorage("downloadPath") private var downloadPath = ""
    @AppStorage("showAddDialog") private var showAddDialog = true
    @AppStorage("addStopped") private var addStopped = false
    @AppStorage("addToTop") private var addToTop = false
    @AppStorage("stopCondition") private var stopCondition = 0
    @AppStorage("preallocate") private var preallocate = false
    @AppStorage("defaultContentLayout") private var defaultContentLayout = 0
    @AppStorage("mergeTrackers") private var mergeTrackers = 0
    @AppStorage("deleteTorrentAfterAdding") private var deleteTorrentAfterAdding = false
    @AppStorage("incompleteEnabled") private var incompleteEnabled = false
    @AppStorage("incompletePath") private var incompletePath = ""
    @AppStorage("appendIncompleteSuffix") private var appendIncompleteSuffix = false
    @AppStorage("excludedNamesEnabled") private var excludedNamesEnabled = false
    @AppStorage("excludedNames") private var excludedNames = ""
    @AppStorage("copyTorrentEnabled") private var copyTorrentEnabled = false
    @AppStorage("copyTorrentPath") private var copyTorrentPath = ""
    @AppStorage("copyFinishedEnabled") private var copyFinishedEnabled = false
    @AppStorage("copyFinishedPath") private var copyFinishedPath = ""
    @AppStorage("autoManaged") private var autoManaged = false
    @AppStorage("relocateOnCategoryChange") private var relocateOnCategoryChange = true
    @AppStorage("relocateOnPathChange") private var relocateOnPathChange = false
    @AppStorage("useSubcategories") private var useSubcategories = false

    var body: some View {
        SettingsForm {
            SettingsSection("When Adding a Torrent") {
                Toggle("Show the Add Torrent dialog", isOn: $showAddDialog)
                Picker("Content layout", selection: $defaultContentLayout) {
                    ForEach(TorrentContentLayout.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Toggle("Don\u{2019}t start it automatically", isOn: $addStopped)
                Picker("Stop when", selection: $stopCondition) { ForEach(StopCondition.allCases) { Text($0.label).tag($0.rawValue) } }
                Toggle("Add to the top of the queue", isOn: $addToTop)
                Picker("If it is already in the list", selection: $mergeTrackers) {
                    Text("Ask to add new trackers").tag(0)
                    Text("Add new trackers").tag(1)
                    Text("Change nothing").tag(2)
                }
                Toggle("Move the torrent file to the Trash afterwards", isOn: $deleteTorrentAfterAdding)
            }
            SettingsSection("Files") {
                Toggle("Reserve disk space for all files", isOn: $preallocate)
                Toggle("Add .!qB to the names of incomplete files", isOn: $appendIncompleteSuffix)
                ListSetting(title: "Leave out files with these names", note: "One per line. * and ? stand for any letters: *.nfo, sample*", isOn: $excludedNamesEnabled, text: $excludedNames)
            }
            SettingsSection("Folders") {
                FolderField(title: "Save to", path: $downloadPath, placeholder: (TorrentSettings.downloadPath as NSString).abbreviatingWithTildeInPath)
                folder("Keep incomplete torrents in another folder", $incompleteEnabled, $incompletePath)
                folder("Copy torrent files to a folder", $copyTorrentEnabled, $copyTorrentPath)
                folder("Copy torrent files of finished downloads", $copyFinishedEnabled, $copyFinishedPath)
            }
            SettingsSection("Automatic Management") {
                Toggle(isOn: $autoManaged) {
                    Text("Categories decide where new torrents go")
                    Text("Each torrent can also be switched in its menu.")
                }
                Toggle("Move them when their category changes", isOn: $relocateOnCategoryChange)
                Toggle("Move them when a folder changes", isOn: $relocateOnPathChange)
                Toggle(isOn: $useSubcategories) {
                    Text("Use subcategories")
                    Text("\u{201C}Films/Old\u{201D} is shown inside \u{201C}Films\u{201D}.")
                }
            }
        }
    }

    @ViewBuilder
    private func folder(_ title: String, _ isOn: Binding<Bool>, _ path: Binding<String>) -> some View {
        Toggle(title, isOn: isOn)
        if isOn.wrappedValue { FolderField(title: "Folder", path: path, placeholder: "Choose a folder") }
    }
}

#Preview {
    DownloadsSettingsView()
        .frame(width: 700, height: 560)
}
