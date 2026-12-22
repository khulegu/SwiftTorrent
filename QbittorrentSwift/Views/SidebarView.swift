import SwiftUI
import AppKit

struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @State private var addingCategory = false
    @State private var newCategoryName = ""
    @State private var isStatusExpanded = true

    var body: some View {
        @Bindable var model = model

        List(selection: $model.sidebarSelection) {
            Section(isExpanded: $isStatusExpanded) {
                ForEach(StatusFilter.allCases) { filter in
                    SidebarRow(symbol: filter.symbol, label: filter.label)
                        .badge(model.count(for: filter))
                        .tag(SidebarSelection.status(filter))
                }
            } header: {
                Text("Status")
            }

            Section("Categories") {
                SidebarRow(symbol: "folder", label: "All")
                    .badge(model.torrents.count)
                    .tag(SidebarSelection.categoryAll)
                SidebarRow(symbol: "folder", label: "Uncategorized")
                    .badge(model.uncategorizedCount)
                    .tag(SidebarSelection.uncategorized)
                ForEach(model.categories, id: \.name) { category in
                    SidebarRow(symbol: "circle.fill", label: category.name, dotColor: Self.categoryColor(category.name))
                        .badge(category.count)
                        .tag(SidebarSelection.category(category.name))
                        .contextMenu {
                            Button("Set Save Path…") { setCategoryPath(category.name) }
                            if model.categoryPath(category.name) != nil {
                                Button("Clear Save Path") { model.setCategoryPath(category.name, path: "") }
                            }
                            Divider()
                            Button("Remove Category", role: .destructive) { model.deleteCategory(category.name) }
                        }
                }
            }

            Section("Tags") {
                ForEach(tags, id: \.self) { tag in
                    SidebarRow(symbol: "tag", label: tag)
                        .badge(model.torrents.filter { $0.tags.contains(tag) }.count)
                        .tag(SidebarSelection.tag(tag))
                }
            }

            Section("Trackers") {
                ForEach(trackerHosts, id: \.self) { host in
                    SidebarRow(symbol: "antenna.radiowaves.left.and.right", label: host)
                        .badge(model.torrents.filter { torrent in
                            torrent.trackers.contains { AppModel.trackerHost($0.url) == host }
                        }.count)
                        .tag(SidebarSelection.tracker(host))
                }
            }
        }
        .listStyle(.sidebar)
        .alert("New Category", isPresented: $addingCategory) {
            TextField("Name", text: $newCategoryName)
            Button("Create") {
                let name = newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                model.createCategory(name)
                model.sidebarSelection = .category(name)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Enter a name for the new category.")
        }
    }

    /// A stable Finder-tag-style color per category name.
    static func categoryColor(_ name: String) -> Color {
        let palette: [Color] = [.red, .orange, .yellow, .green, .blue, .purple, .pink, .teal]
        var hash = 5381
        for byte in name.utf8 { hash = (hash &* 33) ^ Int(byte) }
        return palette[abs(hash) % palette.count]
    }

    private func setCategoryPath(_ name: String) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Set"
        if let existing = model.categoryPath(name), !existing.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: existing)
        }
        if panel.runModal() == .OK, let url = panel.url { model.setCategoryPath(name, path: url.path) }
    }

    private var tags: [String] {
        Array(Set(model.torrents.flatMap(\.tags))).sorted()
    }

    private var trackerHosts: [String] {
        let urls = model.torrents.flatMap { $0.trackers }
            .map(\.url)
            .filter { $0.hasPrefix("udp://") || $0.hasPrefix("http") }
        let hosts = urls.compactMap { URL(string: $0)?.host }
        return Array(Set(hosts)).sorted()
    }
}

#Preview {
    SidebarView()
        .environment(AppModel())
        .frame(width: 240, height: 520)
}
