import Foundation
import Observation

/// The servers the person has added, and whose torrents the main window shows. This Mac's own
/// session is always there and goes on while the window shows a server.
@MainActor
@Observable
final class Servers {
    static let shared = Servers(local: .shared)

    private(set) var list: [RemoteServer] = []
    /// What the main window, the menus and the statistics show.
    private(set) var current: AppModel
    /// The server in the dialog, new or not.
    var draft: RemoteServer?
    /// ⌘K was pressed: the picker in the sidebar opens its menu and sets this back.
    var isSwitching = false

    @ObservationIgnored private let local: AppModel
    /// The last connection to each server that was shown, so that it is there at once the next time.
    @ObservationIgnored private var earlier: [RemoteServer.ID: RemoteEngine] = [:]
    private static let listKey = "remoteServers", currentKey = "currentServer"

    init(local: AppModel) {
        self.local = local
        current = local
        list = (try? JSONDecoder().decode([RemoteServer].self, from: Data(TorrentSettings.text(Self.listKey).utf8))) ?? []
        if let server = list.first(where: { $0.id.uuidString == TorrentSettings.text(Self.currentKey) }) { show(server) }
    }

    /// As it is in the list, because the connection only knows how the server was when it began.
    var currentServer: RemoteServer? { current.remote.map { remote in list.first { $0.id == remote.server.id } ?? remote.server } }

    func add() { draft = RemoteServer() }

    /// nil shows this Mac.
    func show(_ server: RemoteServer?) {
        let before = current.remote?.server, left = current.leave()
        if let old = current.remote { earlier[old.server.id] = old }
        if let server {
            let engine = RemoteEngine(server: server, secret: Keychain.password(server.keychainItem) ?? "", parser: local.engine, after: earlier[server.id])
            current = AppModel(remote: engine, local: local)
        } else {
            current = local
        }
        // The same server again is one that was edited.
        if let before, before.id == server?.id { left.forEach { current.open($0) } } else { current.offer(left, meantFor: before?.displayName ?? "") }
        UserDefaults.standard.set(server?.id.uuidString ?? "", forKey: Self.currentKey)
    }

    /// Without `shows`, the main window stays with the torrents it has, unless they are this server's.
    func save(_ server: RemoteServer, secret: String, shows: Bool = true) {
        Keychain.setPassword(secret, for: server.keychainItem)
        if let index = list.firstIndex(where: { $0.id == server.id }) { list[index] = server } else { list.append(server) }
        store()
        if shows || currentServer?.id == server.id { show(server) }
    }

    func remove(_ server: RemoteServer) {
        if currentServer?.id == server.id { show(nil) }
        earlier[server.id] = nil
        list.removeAll { $0.id == server.id }
        Keychain.setPassword("", for: server.keychainItem)
        store()
    }

    /// After a connection. What was found before stays when the server tells nothing.
    func found(_ kind: RemoteKind?, for server: RemoteServer) {
        guard let kind, let index = list.firstIndex(where: { $0.id == server.id && $0.address == server.address }), list[index].foundKind != kind else { return }
        list[index].foundKind = kind
        store()
    }

    /// The order is also that of the menus and their shortcuts.
    func move(_ server: RemoteServer, by step: Int) {
        guard let index = list.firstIndex(where: { $0.id == server.id }), list.indices.contains(index + step) else { return }
        list.swapAt(index, index + step)
        store()
    }

    private func store() {
        guard let data = try? JSONEncoder().encode(list) else { return }
        UserDefaults.standard.set(String(decoding: data, as: UTF8.self), forKey: Self.listKey)
    }
}
