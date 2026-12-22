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
            .sheet(item: Binding(get: { model.alreadyInList }, set: { _ in })) { found in
                AlreadyInListSheet(found: found) { model.finishAlreadyInList(addsTrackers: $0) }
            }
            .sheet(item: Binding(get: { model.message }, set: { _ in })) { message in
                MessageSheet(message: message) { model.message = nil }
            }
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
            .sheet(isPresented: Binding(get: { model.whenDoneCountdown != nil }, set: { _ in })) { WhenDoneSheet(model: model, action: model.whenDone) }
    }

    /// The Add dialog closes through its own buttons, which take the request off the queue, so
    /// there is nothing to do when SwiftUI writes nil.
    private var nextRequest: Binding<AddRequest?> {
        Binding(get: { model.alreadyInList == nil && model.message == nil ? model.addQueue.first : nil }, set: { _ in })
    }

    private func isPresented(_ matches: @escaping (TorrentPrompt?) -> Bool) -> Binding<Bool> {
        Binding(get: { matches(model.prompt) }, set: { if !$0 { model.prompt = nil } })
    }
}
