import SwiftUI

/// Asks for one line of text, or for several with one thing per line.
struct LineSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    var torrents: [Torrent] = []
    var field = "Name"
    var example = ""
    var note = ""
    var isList = false
    /// Saving nothing is a choice too, for a comment.
    var mayBeEmpty = false
    let button: String
    let finish: (String) -> Void
    @State private var text: String
    @FocusState private var isTyping: Bool

    init(_ title: String, text: String = "", torrents: [Torrent] = [], field: String = "Name", example: String = "", note: String = "",
         isList: Bool = false, mayBeEmpty: Bool = false, button: String, finish: @escaping (String) -> Void) {
        self.title = title
        self.torrents = torrents
        self.field = field
        self.example = example
        self.note = note
        self.isList = isList
        self.mayBeEmpty = mayBeEmpty
        self.button = button
        self.finish = finish
        _text = State(initialValue: text)
    }

    /// Not a constant in `body`: the Return key would keep the text from when the button first
    /// appeared, and only a click would get the current one.
    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        DialogFrame(title) {
            TorrentsBox(torrents: torrents)
            if isList {
                LinesEditor(text: $text, example: example).frame(height: 90).focused($isTyping).accessibilityLabel(field)
            } else if torrents.isEmpty {
                Form { TextField(field, text: $text, prompt: Text(example)).focused($isTyping) }.formStyle(.columns)
            } else {
                TextField(field, text: $text, prompt: Text(example)).labelsHidden().focused($isTyping)
            }
            if !note.isEmpty { Text(note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        } buttons: {
            CancelButton { dismiss() }
            Button(button) { dismiss(); finish(trimmed) }.keyboardShortcut(.defaultAction).disabled(trimmed.isEmpty && !mayBeEmpty)
        }
        .defaultFocus($isTyping, true)
        .onAppear { isTyping = true }
    }
}

struct NewCategorySheet: View {
    @Environment(\.dismiss) private var dismiss
    /// The category it goes in, "" for none.
    var parent = ""
    var isRemote = false
    /// Names that can't be used again.
    var taken: [String] = []
    /// The full name of the new category, and its folder.
    let create: (_ name: String, _ folder: String) -> Void
    @State private var name = ""
    @State private var folder = ""
    /// nil as long as it follows the name.
    @State private var chosenIcon: CategoryIcon?
    @FocusState private var isTyping: Bool

    /// Not a constant in `body`, see `LineSheet`.
    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var fullName: String { parent.isEmpty ? trimmed : parent + "/" + trimmed }
    private var isTaken: Bool { taken.contains(fullName) }

    var body: some View {
        DialogFrame(parent.isEmpty ? "New category" : "New category in \u{201C}\(parent)\u{201D}") {
            Form {
                TextField("Name", text: $name, prompt: Text("For example Movies")).focused($isTyping)
                FolderRow(title: "Save to", path: $folder, placeholder: isRemote ? "As on the server" : "A folder with its name", isTyped: isRemote, canClear: true)
            }
            .formStyle(.columns)
            if isTaken { Text("There is already a category with this name.").font(.callout).foregroundStyle(.red) }
            // Blue, because the category's own colour would change with every letter.
            CategoryIconPicker(icon: Binding(get: { chosenIcon ?? .fitting(fullName) }, set: { chosenIcon = $0 }), color: .accentColor)
        } buttons: {
            CancelButton { dismiss() }
            Button("Create", action: finish).keyboardShortcut(.defaultAction).disabled(trimmed.isEmpty || isTaken)
        }
        .defaultFocus($isTyping, true)
        .onAppear { isTyping = true }
    }

    private func finish() {
        dismiss()
        create(fullName, folder.trimmingCharacters(in: .whitespaces))
        if let chosenIcon { CategoryIcons.shared.choose(chosenIcon, for: fullName) }
    }
}

/// The dialogs of `TorrentPrompt` that ask for text.
struct TextPrompts: ViewModifier {
    let model: AppModel

    private struct Item: Identifiable {
        let prompt: TorrentPrompt
        var id: String { String(describing: prompt) }
    }

    func body(content: Content) -> some View {
        content.sheet(item: Binding(get: { model.prompt.flatMap { $0.asksForText ? Item(prompt: $0) : nil } },
                                    set: { if $0 == nil { model.prompt = nil } })) { sheet($0.prompt) }
    }

    private func torrents(_ ids: Set<Torrent.ID>) -> [Torrent] { model.torrents.filter { ids.contains($0.id) } }
    private func lines(_ text: String) -> [String] { text.split(whereSeparator: \.isWhitespace).map(String.init) }

    @ViewBuilder
    private func sheet(_ prompt: TorrentPrompt) -> some View {
        let start = model.startText(prompt)
        switch prompt {
        case .rename(let id):
            LineSheet("Rename this torrent", text: start, torrents: torrents([id]), note: "The files on the disk keep their names.", button: "Rename") { model.renameTorrent(id, name: $0) }
        case .newCategory(let ids):
            NewCategorySheet(isRemote: model.isRemote) { name, folder in
                model.createCategory(name, folder: folder)
                ids.forEach { model.setCategory($0, name) }
            }
        case .newSubcategory(let parent):
            NewCategorySheet(parent: parent, isRemote: model.isRemote) { model.createCategory($0, folder: $1) }
        case .addTag(let ids):
            LineSheet("Add a tag", torrents: torrents(ids), example: "For example 4K", button: "Add") { model.toggleTag($0, on: ids, enabled: true) }
        case .newTag:
            LineSheet("New tag", example: "For example 4K", button: "Create") { model.createTag($0) }
        case .renameTag(let name):
            LineSheet("Rename \u{201C}\(name)\u{201D}", text: start, note: "All its torrents get the new name.", button: "Rename") { model.renameTag(name, to: $0) }
        case .comment(let id):
            LineSheet("Comment", text: start, torrents: torrents([id]), field: "Comment", isList: true, mayBeEmpty: true, button: "Save") { model.engine.setComment(id, $0) }
        case .addTracker(let id):
            LineSheet("Add trackers", torrents: torrents([id]), field: "Trackers", example: "udp://tracker.example.org:1337/announce", note: "One address per line.", isList: true, button: "Add") { model.addTrackers(id, urls: lines($0)) }
        case .editTracker(let id, let url):
            LineSheet("Edit this tracker", text: start, torrents: torrents([id]), field: "Address", button: "Save") { model.replaceTracker(id, url, with: $0) }
        case .addWebSeeds(let id):
            LineSheet("Add HTTP sources", torrents: torrents([id]), field: "HTTP sources", example: "https://example.org/files/", note: "One address per line.", isList: true, button: "Add") { model.engine.addWebSeeds(id, urls: lines($0)) }
        case .editWebSeed(let id, let url):
            LineSheet("Edit this HTTP source", text: start, torrents: torrents([id]), field: "Address", button: "Save") {
                guard $0 != url else { return }
                model.engine.addWebSeeds(id, urls: [$0])
                model.engine.removeWebSeeds(id, urls: [url])
            }
        case .addPeers(let id):
            LineSheet("Add peers", torrents: torrents([id]), field: "Peers", example: "192.0.2.1:6881", note: "One per line, with the port.", isList: true, button: "Add") { model.addPeers(id, text: $0) }
        case .location(let ids):
            LineSheet(ids.count == 1 ? "Move this torrent" : "Move \(ids.count) torrents", text: start, torrents: torrents(ids), field: "Folder",
                      note: "The full path of a folder on \(model.remote?.server.displayName ?? "the server").", button: "Move") { path in ids.forEach { model.engine.setLocation($0, path: path) } }
        case .categoryPath(let name):
            LineSheet("Folder of \u{201C}\(name)\u{201D}", text: start, field: "Save to", note: "A folder on the server. Leave it empty for the usual one.", mayBeEmpty: true, button: "Save") { model.setCategoryPath(name, path: $0) }
        case .categoryIcon(let name):
            CategoryIconSheet(name: name)
        case .poster(let id):
            if let torrent = model.torrent(id) { ChoosePosterSheet(torrent: torrent) }
        case .editTrackers, .renameFiles, .limits, .remove:
            EmptyView()
        }
    }
}

#if DEBUG
#Preview("Rename") { LineSheet("Rename this torrent", text: "Ubuntu 24.04.1", torrents: [MockData.make().torrents[1]], note: "The files on the disk keep their names.", button: "Rename") { _ in } }
#Preview("New category") { NewCategorySheet { _, _ in } }
#Preview("Add trackers") { LineSheet("Add trackers", torrents: [MockData.make().torrents[1]], example: "udp://tracker.example.org:1337/announce", note: "One address per line.", isList: true, button: "Add") { _ in } }
#Preview("New tag") { LineSheet("New tag", example: "For example 4K", button: "Create") { _ in } }
#endif
