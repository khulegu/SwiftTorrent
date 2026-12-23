import SwiftUI

/// The categories of this Mac: their icons and folders, and what they do with torrents. And its tags.
struct CategoriesSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Servers.self) private var servers
    @AppStorage("defaultCategory") private var defaultCategory = ""
    @AppStorage("autoManaged") private var autoManaged = false
    @AppStorage("relocateOnCategoryChange") private var relocateOnCategoryChange = true
    @AppStorage("relocateOnPathChange") private var relocateOnPathChange = false
    @AppStorage("useSubcategories") private var useSubcategories = false
    @State private var dialog: CategoryDialog?

    var body: some View {
        let names = model.categoryNames, unused = model.unusedCategories
        SettingsForm {
            SettingsSection("Categories") {
                if names.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "folder").font(.system(size: 28)).foregroundStyle(.secondary).padding(.bottom, 2)
                        Text("No Categories").font(.headline)
                        Text("Sort your torrents, for example into Movies and Music. Each category can have its own folder.")
                            .foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                }
                ForEach(names, id: \.self) { name in
                    CategoryRow(name: name, folder: model.categoryFolders[name] ?? "", count: model.counts[.category(name)], isNested: useSubcategories) { dialog = $0 }
                }
                HStack {
                    if !unused.isEmpty { Button("Remove Unused…") { dialog = .remove(unused) }.help("Remove the categories without torrents") }
                    Spacer()
                    Button("Add Category…") { dialog = .new(parent: "") }
                }
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if !names.isEmpty, !autoManaged { Text("Torrents only go to these folders when their category decides it. That is off for new torrents, see Automatic Management.") }
                    if let server = servers.currentServer { Text("These are the categories of this Mac. Those of \u{201C}\(server.displayName)\u{201D} are in the sidebar of the main window.") }
                }
            }
            SettingsSection("Tags") {
                if model.tagNames.isEmpty {
                    Text("A torrent has one category, but it can have many tags, like \u{201C}4K\u{201D} or \u{201C}to watch\u{201D}.").foregroundStyle(.secondary)
                }
                ForEach(model.tagNames, id: \.self) { name in
                    TagRow(name: name, count: model.counts[.tag(name)]) { dialog = $0 }
                }
                HStack {
                    if !model.unusedTags.isEmpty { Button("Remove Unused…") { dialog = .removeTags(model.unusedTags) }.help("Remove the tags without torrents") }
                    Spacer()
                    Button("Add Tag…") { dialog = .newTag }
                }
            }
            SettingsSection("New Torrents") {
                Picker("Category for new torrents", selection: $defaultCategory) {
                    Text("None").tag("")
                    Divider()
                    // One that was typed in the Add dialog may not be there yet.
                    ForEach(names.contains(defaultCategory) || defaultCategory.isEmpty ? names : names + [defaultCategory], id: \.self) { CategoryLabel(name: $0).tag($0) }
                }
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
        .sheet(item: $dialog) { dialog in
            switch dialog {
            case .new(let parent): NewCategorySheet(parent: parent, taken: names) { model.createCategory($0, folder: $1) }
            case .edit(let name): EditCategorySheet(name: name, model: model)
            case .remove(let names): RemoveCategoriesDialog(names: names, model: model)
            case .newTag: LineSheet("New tag", example: "For example 4K", button: "Create") { model.createTag($0) }
            case .renameTag(let name):
                LineSheet("Rename \u{201C}\(name)\u{201D}", text: name, note: "All its torrents get the new name.", button: "Rename") { model.renameTag(name, to: $0) }
            case .removeTags(let names): RemoveTagsDialog(names: names, model: model)
            }
        }
    }
}

private enum CategoryDialog: Identifiable {
    case new(parent: String), edit(String), remove([String])
    case newTag, renameTag(String), removeTags([String])
    var id: String { String(describing: self) }
}

private struct CategoryRow: View {
    let name: String
    let folder: String
    let count: Int
    /// "Films/Old" goes inside "Films".
    let isNested: Bool
    let open: (CategoryDialog) -> Void

    private var depth: Int { isNested ? name.filter { $0 == "/" }.count : 0 }

    var body: some View {
        let icon = CategoryIcons.shared[name]
        HStack(spacing: 10) {
            Image(systemName: icon.symbol).font(icon == .dot ? .caption2 : .title3).foregroundStyle(CategoryIcon.color(of: name)).frame(width: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(depth > 0 ? String(name.split(separator: "/").last ?? "") : name).lineLimit(1).truncationMode(.middle)
                Text((folder as NSString).abbreviatingWithTildeInPath).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(folder)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            Text(count == 0 ? "No torrents" : counted(count, "torrent")).font(.callout).foregroundStyle(.secondary).monospacedDigit().fixedSize()
            Button("Edit…") { open(.edit(name)) }
            Menu { choices } label: { Image(systemName: "ellipsis") }
                .menuIndicator(.hidden).fixedSize().accessibilityLabel("More")
        }
        .padding(.leading, CGFloat(depth) * 20)
        .padding(.vertical, 3)
        .contentShape(.rect)
        .contextMenu { choices }
    }

    @ViewBuilder
    private var choices: some View {
        Group {
            Button("Edit…", systemImage: "pencil") { open(.edit(name)) }
            if isNested { Button("New Subcategory…", systemImage: "folder.badge.plus") { open(.new(parent: name)) } }
            Divider()
            Button("Remove…", systemImage: "trash", role: .destructive) { open(.remove([name])) }
        }
        .labelStyle(.titleAndIcon)
    }
}

private struct TagRow: View {
    let name: String
    let count: Int
    let open: (CategoryDialog) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "tag").foregroundStyle(.secondary).frame(width: 26).accessibilityHidden(true)
            Text(name).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            Text(count == 0 ? "No torrents" : counted(count, "torrent")).font(.callout).foregroundStyle(.secondary).monospacedDigit().fixedSize()
            Button("Rename…") { open(.renameTag(name)) }
            Menu { choices } label: { Image(systemName: "ellipsis") }
                .menuIndicator(.hidden).fixedSize().accessibilityLabel("More")
        }
        .contentShape(.rect)
        .contextMenu { choices }
    }

    @ViewBuilder
    private var choices: some View {
        Group {
            Button("Rename…", systemImage: "pencil") { open(.renameTag(name)) }
            Divider()
            Button("Remove…", systemImage: "trash", role: .destructive) { open(.removeTags([name])) }
        }
        .labelStyle(.titleAndIcon)
    }
}

/// The folder and the icon of a category.
private struct EditCategorySheet: View {
    @Environment(\.dismiss) private var dismiss
    let name: String
    let model: AppModel
    @State private var folder: String
    @State private var icon: CategoryIcon

    init(name: String, model: AppModel) {
        self.name = name
        self.model = model
        _folder = State(initialValue: model.categoryPath(name) ?? "")
        _icon = State(initialValue: CategoryIcons.shared[name])
    }

    private var isMoved: Bool { folder != model.categoryPath(name) ?? "" }

    /// How many torrents go along to another folder.
    private var moving: Int {
        guard isMoved, TorrentSettings.relocateOnPathChange else { return 0 }
        return model.torrents.filter { $0.isAutoManaged && model.matches($0, .category(name)) }.count
    }

    var body: some View {
        DialogFrame("Edit \u{201C}\(name)\u{201D}") {
            Form { FolderRow(title: "Save to", path: $folder, placeholder: "A folder with its name", canClear: true) }.formStyle(.columns)
            if moving > 0 {
                Text("\(counted(moving, "torrent")) \(moving == 1 ? "moves" : "move") to the new folder.").font(.callout).foregroundStyle(.secondary)
            }
            CategoryIconPicker(icon: $icon, color: CategoryIcon.color(of: name))
        } buttons: {
            CancelButton { dismiss() }
            Button("Save", action: save).keyboardShortcut(.defaultAction)
        }
    }

    private func save() {
        if isMoved { model.setCategoryPath(name, path: folder) }
        // One that wasn't touched goes on following the name.
        if icon != CategoryIcons.shared[name] { CategoryIcons.shared.choose(icon, for: name) }
        dismiss()
    }
}

private struct RemoveCategoriesDialog: View {
    @Environment(\.dismiss) private var dismiss
    let names: [String]
    let model: AppModel

    /// The ones inside go too, or they would bring it back.
    private var all: [String] {
        guard model.usesSubcategories else { return names }
        return model.categoryNames.filter { name in names.contains { name == $0 || name.hasPrefix($0 + "/") } }
    }

    private var title: String { names.count == 1 ? "Remove \u{201C}\(names[0])\u{201D}?" : "Remove \(names.count) unused categories?" }

    private var note: String {
        let all = all, inside = all.count - names.count
        let count = model.torrents.filter { all.contains($0.category) }.count
        var parts: [String] = []
        if names.count > 1 { parts.append(names.joined(separator: ", ") + ".") }
        if inside > 0 { parts.append("The \(inside == 1 ? "category" : "\(inside) categories") inside it \(inside == 1 ? "goes" : "go") too.") }
        parts.append(count == 0 ? "No torrents are in \(names.count == 1 ? "it" : "them")."
                     : "\(count == 1 ? "Its torrent stays" : "Its \(count) torrents stay") in the list without a category. No files are moved or deleted.")
        return parts.joined(separator: " ")
    }

    var body: some View {
        DialogFrame(title) {
            Text(note).fixedSize(horizontal: false, vertical: true)
        } buttons: {
            CancelButton { dismiss() }
            Button("Remove", role: .destructive) { all.forEach(model.deleteCategory); dismiss() }.tint(.red)
        }
    }
}

private struct RemoveTagsDialog: View {
    @Environment(\.dismiss) private var dismiss
    let names: [String]
    let model: AppModel

    private var note: String {
        if names.count > 1 { return names.joined(separator: ", ") + ". No torrents have them." }
        let count = model.counts[.tag(names[0])]
        return count == 0 ? "No torrents have it." : "It goes away from \(counted(count, "torrent")). The torrents and their files stay."
    }

    var body: some View {
        DialogFrame(names.count == 1 ? "Remove the tag \u{201C}\(names[0])\u{201D}?" : "Remove \(names.count) unused tags?") {
            Text(note).fixedSize(horizontal: false, vertical: true)
        } buttons: {
            CancelButton { dismiss() }
            Button("Remove", role: .destructive) { names.forEach(model.deleteTag); dismiss() }.tint(.red)
        }
    }
}

#if DEBUG
#Preview {
    CategoriesSettingsView()
        .environment(AppModel())
        .environment(Servers(local: AppModel()))
        .frame(width: 540, height: 620)
}
#endif
