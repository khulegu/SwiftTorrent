import SwiftUI

/// Shows every dialog the model asks for: adding, duplicates, errors, and the ones that act on
/// torrents already in the list.
struct TorrentPrompts: ViewModifier {
    @Bindable var model: AppModel

    func body(content: Content) -> some View {
        content
            .sheet(item: nextRequest) { request in
                AddTorrentSheet(
                    request: request,
                    remote: model.remote,
                    onAdd: { source, isFile, options in model.finish(request, source: source, isFile: isFile, options: options) },
                    onCancel: { model.cancel(request) }
                )
            }
            .confirmationDialog("Already in the List", isPresented: Binding(get: { !model.pendingMerges.isEmpty }, set: { _ in }),
                                presenting: model.pendingMerges.first) { merge in
                Button("Merge Trackers") { model.finish(merge, mergeTrackers: true) }
                Button("Don\u{2019}t Merge", role: .cancel) { model.finish(merge, mergeTrackers: false) }
            } message: { merge in
                Text("\(merge.name.isEmpty ? "This torrent" : merge.name) is already in the list. Add the trackers from the new source to it?")
            }
            .alert(model.errorTitle ?? model.remote.map { "That Didn\u{2019}t Work on \($0.server.displayName)" } ?? "Couldn\u{2019}t Add or Save the Torrent", isPresented: Binding(
                get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil; model.errorTitle = nil } })) {
                Button("OK") {}
            } message: { Text(model.errorMessage ?? "") }
            .modifier(TextPrompts(model: model))
            .sheet(isPresented: $model.showsImport) { ImportSheet() }
            .sheet(isPresented: $model.showsLinks) { LinksSheet() }
            .sheet(isPresented: isPresented { if case .remove = $0 { true } else { false } }) {
                if case .remove(let ids) = model.prompt {
                    RemoveSheet(question: RemovalQuestion(model.torrents.filter { ids.contains($0.id) }, server: model.remote?.server.displayName)) {
                        model.beginRemoval(ids, files: $0, wasAsked: true)
                    }
                }
            }
            .sheet(isPresented: isPresented { if case .limits = $0 { true } else { false } }) {
                if case .limits(let ids) = model.prompt { TorrentLimitsSheet(torrents: model.filteredTorrents.filter { ids.contains($0.id) }) }
            }
            .sheet(isPresented: isPresented { if case .editTrackers = $0 { true } else { false } }) {
                if case .editTrackers(let id) = model.prompt { TrackersSheet(id: id) }
            }
            .sheet(isPresented: isPresented { if case .renameFiles = $0 { true } else { false } }) {
                if case .renameFiles(let id) = model.prompt { RenameFilesSheet(id: id) }
            }
            .modifier(WhenDonePrompt(model: model))
    }

    /// The Add dialog closes through its own buttons, which take the request off the queue, so
    /// there is nothing to do when SwiftUI writes nil.
    private var nextRequest: Binding<AddRequest?> {
        Binding(get: { model.pendingMerges.isEmpty && model.errorMessage == nil ? model.addQueue.first : nil }, set: { _ in })
    }

    private func isPresented(_ matches: @escaping (TorrentPrompt?) -> Bool) -> Binding<Bool> {
        Binding(get: { matches(model.prompt) }, set: { if !$0 { model.prompt = nil } })
    }
}

/// The dialogs that ask for one line of text.
private struct TextPrompts: ViewModifier {
    @Bindable var model: AppModel

    private struct Wording {
        var title: String, field: String, button: String, message = ""
    }

    func body(content: Content) -> some View {
        content.alert(wording?.title ?? "", isPresented: Binding(
            get: { wording != nil }, set: { if !$0 { model.prompt = nil } })) {
            if let wording {
                TextField(wording.field, text: $model.promptText)
                Button(wording.button, action: finish)
                Button("Cancel", role: .cancel) {}
            }
        } message: { Text(wording?.message ?? "") }
    }

    private var wording: Wording? {
        switch model.prompt {
        case .rename: Wording(title: "Rename Torrent", field: "Name", button: "Rename", message: "The files on disk keep their names.")
        case .newCategory: Wording(title: "New Category", field: "Name", button: "Create")
        case .newSubcategory(let parent): Wording(title: "New Subcategory", field: "Name", button: "Create", message: "Inside \u{201C}\(parent)\u{201D}.")
        case .addTag: Wording(title: "Add Tag", field: "Tag", button: "Add")
        case .newTag: Wording(title: "New Tag", field: "Tag", button: "Create")
        case .editTracker: Wording(title: "Edit Tracker", field: "Address", button: "Save")
        case .addWebSeeds: Wording(title: "Add HTTP Sources", field: "Addresses", button: "Add", message: "Separate several addresses with spaces.")
        case .editWebSeed: Wording(title: "Edit HTTP Source", field: "Address", button: "Save")
        case .addPeers: Wording(title: "Add Peers", field: "Address:port", button: "Add", message: "For example 192.0.2.1:6881. Separate several with spaces.")
        case .comment: Wording(title: "Comment", field: "Comment", button: "Save")
        case .addTracker: Wording(title: "Add Trackers", field: "Tracker addresses", button: "Add", message: "Separate several addresses with spaces.")
        case .location: Wording(title: "Move To", field: "Folder", button: "Move", message: "The full path of a folder on the server.")
        case .categoryPath(let name): Wording(title: "Save Path", field: "Folder", button: "Save", message: "Where the server saves torrents in \u{201C}\(name)\u{201D}. Leave it empty for the usual folder.")
        default: nil
        }
    }

    private func finish() {
        let text = model.promptText.trimmingCharacters(in: .whitespacesAndNewlines)
        if case .comment(let id) = model.prompt { model.engine.setComment(id, text); return }   // may be emptied
        if case .categoryPath(let name) = model.prompt { model.setCategoryPath(name, path: text); return }
        guard !text.isEmpty else { return }
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        switch model.prompt {
        case .rename(let id): model.renameTorrent(id, name: text)
        case .newCategory(let ids):
            model.createCategory(text)
            ids.forEach { model.setCategory($0, text) }
        case .addTag(let ids): model.toggleTag(text, on: ids, enabled: true)
        case .addTracker(let id): model.addTrackers(id, urls: words)
        case .newSubcategory(let parent): model.createCategory(parent + "/" + text)
        case .newTag: model.createTag(text)
        case .editTracker(let id, let url): model.replaceTracker(id, url, with: text)
        case .addWebSeeds(let id): model.engine.addWebSeeds(id, urls: words)
        case .editWebSeed(let id, let url):
            guard text != url else { break }
            model.engine.addWebSeeds(id, urls: [text])
            model.engine.removeWebSeeds(id, urls: [url])
        case .addPeers(let id): model.addPeers(id, text: text)
        case .location(let ids): ids.forEach { model.engine.setLocation($0, path: text) }
        default: break
        }
    }
}

/// The last chance to keep the Mac on.
private struct WhenDonePrompt: ViewModifier {
    let model: AppModel

    func body(content: Content) -> some View {
        content.alert("All Downloads Are Finished", isPresented: Binding(get: { model.whenDoneCountdown != nil }, set: { _ in })) {
            Button("Cancel", role: .cancel) { model.cancelWhenDone() }
        } message: {
            Text("\(model.whenDone.label) in \(model.whenDoneCountdown ?? 0) seconds.")
        }
    }
}
