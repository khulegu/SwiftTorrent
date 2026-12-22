import SwiftUI

/// The window's toolbar. View > Customize Toolbar… lets people rearrange it, so every item has
/// a stable id and a real label.
struct MainToolbar: CustomizableToolbarContent {
    let model: AppModel

    private var selection: SelectionSummary { model.selectionSummary }

    var body: some CustomizableToolbarContent {
        ToolbarItem(id: "open") {
            Button("Open File", systemImage: "doc.badge.plus") { model.chooseTorrentFiles() }
                .help("Add a torrent file")
        }
        ToolbarItem(id: "link") {
            Button("Add Link", systemImage: "link") { model.addLink() }
                .help("Add a magnet link or the address of a torrent file")
        }
        ToolbarItem(id: "start") {
            Button("Start", systemImage: "play.fill") { model.start(selection.ids) }
                .help("Start the selected torrents")
                .disabled(!selection.canStart)
        }
        ToolbarItem(id: "stop") {
            Button("Stop", systemImage: "stop.fill") { model.stop(selection.ids) }
                .help("Stop the selected torrents")
                .disabled(!selection.canStop)
        }
        ToolbarItem(id: "remove") {
            Button("Remove", systemImage: "trash") { model.requestRemoval(selection.ids) }
                .help("Remove the selected torrents")
                .disabled(selection.isEmpty)
        }
        ToolbarItem(id: "finder") {
            Button("Show in Finder", systemImage: Symbols.finder) { if let id = selection.primary { model.showInFinder(id) } }
                .help("Show the selected torrent in Finder")
                .disabled(selection.isEmpty || model.isRemote)
        }
        .defaultCustomization(.hidden)
        ToolbarItem(id: "details") {
            Button("Details", systemImage: "rectangle.bottomthird.inset.filled") { model.showsDetailPanel.toggle() }
                .help("Show or hide the details of the selected torrent")
                .disabled(selection.isEmpty)
        }
    }
}

#Preview {
    NavigationStack { Color.clear.toolbar(id: "preview") { MainToolbar(model: AppModel()) } }
        .frame(width: 700, height: 160)
}
