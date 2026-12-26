import Foundation
import Observation

/// Whether the servers in the settings answer. The one in the main window is always connected and
/// knows it by itself; the others are asked once, when the page opens.
@MainActor @Observable
final class ServerChecks {
    static let shared = ServerChecks()

    enum Result: Equatable {
        case checking, connected(String), failed(RemoteError)
    }

    private struct Check { var server: RemoteServer; var date: Date; var result: Result }
    private var checks: [RemoteServer.ID: Check] = [:]

    /// nil when the server was changed since, or never asked.
    func result(_ server: RemoteServer) -> Result? {
        checks[server.id].flatMap { $0.server.reaches(server) ? $0.result : nil }
    }

    /// Asks again only after a while. A refusal stays until somebody does something about it,
    /// because a server blocks this Mac after a few wrong passwords.
    func checkIfNeeded(_ server: RemoteServer) {
        if let result = result(server), let date = checks[server.id]?.date {
            if result == .checking || date.timeIntervalSinceNow > -60 { return }
            if case .failed(let error) = result, error.needsPerson { return }
        }
        check(server)
    }

    func check(_ server: RemoteServer) {
        note(server, .checking)
        Task {
            let engine = RemoteEngine(server: server, secret: Keychain.password(server.keychainItem) ?? "", parser: AppModel.shared.engine)
            defer { engine.stop() }
            let result: Result
            do {
                try await engine.connect()
                result = .connected(engine.version)
                Servers.shared.found(engine.kind, for: server)
            } catch {
                result = .failed(error as? RemoteError ?? .notQBittorrent)
            }
            // The server may have been changed or removed meanwhile.
            if self.result(server) == .checking { note(server, result) }
        }
    }

    func note(_ server: RemoteServer, _ result: Result) {
        checks[server.id] = Check(server: server, date: .now, result: result)
    }
}

extension Servers {
    /// How a server is doing. The one in the main window has a connection of its own.
    func result(_ server: RemoteServer) -> ServerChecks.Result? {
        guard currentServer?.id == server.id else { return ServerChecks.shared.result(server) }
        return switch current.connection {
        case .connecting: .checking
        case .connected: .connected(current.remote?.version ?? "")
        case .failed(let error): .failed(error)
        }
    }
}

private extension RemoteServer {
    /// The same way in, whatever the name and the icon are.
    func reaches(_ other: RemoteServer) -> Bool {
        var other = other
        other.name = name
        other.chosenKind = chosenKind
        other.foundKind = foundKind
        return self == other
    }
}
