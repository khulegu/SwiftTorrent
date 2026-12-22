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

    @ObservationIgnored private let local: AppModel
    private static let listKey = "remoteServers", currentKey = "currentServer"

    init(local: AppModel) {
        self.local = local
        current = local
        list = (try? JSONDecoder().decode([RemoteServer].self, from: Data(TorrentSettings.text(Self.listKey).utf8))) ?? []
        if let server = list.first(where: { $0.id.uuidString == TorrentSettings.text(Self.currentKey) }) { show(server) }
    }

    var currentServer: RemoteServer? { current.remote?.server }

    func add() { draft = RemoteServer() }

    /// nil shows this Mac.
    func show(_ server: RemoteServer?) {
        current.finishRemoval()
        current.remote?.stop()
        if let server {
            current = AppModel(remote: RemoteEngine(server: server, secret: Keychain.password(server.keychainItem) ?? "", parser: local.engine), local: local)
        } else {
            current = local
        }
        UserDefaults.standard.set(server?.id.uuidString ?? "", forKey: Self.currentKey)
    }

    func save(_ server: RemoteServer, secret: String) {
        Keychain.setPassword(secret, for: server.keychainItem)
        if let index = list.firstIndex(where: { $0.id == server.id }) { list[index] = server } else { list.append(server) }
        store()
        show(server)
    }

    func remove(_ server: RemoteServer) {
        if currentServer?.id == server.id { show(nil) }
        list.removeAll { $0.id == server.id }
        Keychain.setPassword("", for: server.keychainItem)
        store()
    }

    private func store() {
        guard let data = try? JSONEncoder().encode(list) else { return }
        UserDefaults.standard.set(String(decoding: data, as: UTF8.self), forKey: Self.listKey)
    }
}
