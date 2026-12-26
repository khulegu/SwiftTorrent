import SwiftUI

struct InterfaceSettingsView: View {
    @AppStorage(Appearance.key) private var appearance = Appearance.system
    @AppStorage(TableLook.key) private var tableLook = TableLook.expanded
    @AppStorage("alternatingRows") private var alternatingRows = true
    @AppStorage("colorByState") private var colorByState = false
    @AppStorage(StatusIconStyle.key) private var statusIcons = StatusIconStyle.signs
    @AppStorage(StatusIconStyle.animatesKey) private var animatesStatusIcons = true
    @AppStorage("showDockSpeeds") private var showDockSpeeds = true
    @AppStorage("showSearchTab") private var showSearchTab = true
    @AppStorage("rssEnabled") private var rssEnabled = true

    var body: some View {
        SettingsForm {
            Section {
                Picker("Appearance", selection: $appearance) {
                    ForEach(Appearance.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .id("Appearance")   // for the search
                .onChange(of: appearance) { appearance.apply() }
            }
            SettingsSection("Transfer List") {
                TableLookPicker(look: $tableLook)
                    .id("Table")   // for the search
                Picker("Status icons", selection: $statusIcons) {
                    ForEach(StatusIconStyle.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Animate the icons for metadata, checking and moving", isOn: $animatesStatusIcons)
                    .disabled(statusIcons == .circles)
                Toggle("Use alternating row colors", isOn: $alternatingRows)
                Toggle("Color the status by torrent state", isOn: $colorByState)
                    .disabled(tableLook == .minimal)   // it has no Status column
            }
            PosterSettingsSection()
            SettingsSection("Sidebar") {
                Toggle("Show Search", isOn: $showSearchTab)
                Toggle("Show RSS", isOn: $rssEnabled)
            }
            MenuBarSettingsSection()
            SettingsSection("Dock") {
                DockPreview(showsSpeeds: showDockSpeeds)
                Toggle("Show speeds on the Dock icon", isOn: $showDockSpeeds)
            }
        }
    }
}

#Preview {
    InterfaceSettingsView()
        .environment(AppModel())
        .frame(width: 540, height: 900)
}
