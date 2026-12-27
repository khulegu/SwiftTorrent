import CryptoKit
import Foundation
import os

/// What can go wrong between this Mac and a server, in words for the person.
enum RemoteError: LocalizedError, Equatable {
    case badAddress
    case unreachable(String)
    case untrustedCertificate(String)
    case wrongPassword, wrongKey, banned, needsSignIn
    case redirected(String)
    case notQBittorrent
    case tooOld(String)
    case refused(Int, String)

    var errorDescription: String? {
        switch self {
        case .badAddress: "The address isn\u{2019}t complete."
        case .unreachable(let reason): reason
        case .untrustedCertificate: "The server\u{2019}s certificate isn\u{2019}t signed by anybody this Mac trusts."
        case .wrongPassword: "The user name or password is wrong."
        case .wrongKey: "The server doesn\u{2019}t accept this API key."
        case .banned: "The server has blocked this Mac for a while, after too many wrong passwords."
        case .needsSignIn: "The server asks for a user name and password."
        case .redirected(let address): "The server sends visitors on to \(address). Use that address."
        case .notQBittorrent: "Something answers at this address, but it isn\u{2019}t the web interface of qBittorrent."
        case .tooOld(let version): "qBittorrent \(version) is too old. Version 4.1 or later is needed."
        case .refused(let status, let message):
            message.isEmpty ? (status == 404 ? "The server doesn\u{2019}t know this command or torrent." : "The server answered with error \(status).") : message
        }
    }

    /// Trying again by itself can't help, and with a wrong password it gets this Mac blocked.
    var needsPerson: Bool {
        switch self {
        case .unreachable, .refused: false
        default: true
        }
    }

    /// The server is there but said no to one thing.
    var isRefusal: Bool { if case .refused = self { true } else { false } }
}

/// Speaks qBittorrent's Web API (version 2) with one server.
final class RemoteClient: NSObject, URLSessionTaskDelegate {
    let server: RemoteServer
    private let secret: String
    private var session: URLSession!
    /// The certificate that was turned down last, to be able to say which one.
    private var refusedCertificate: String?

    /// - Parameter cookies: the sign-in of an earlier connection.
    init(server: RemoteServer, secret: String, cookies: [HTTPCookie] = []) {
        self.server = server
        self.secret = secret
        super.init()
        // Ephemeral: the sign-in cookie is neither written to disk nor shared with other servers.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        cookies.forEach { configuration.httpCookieStorage?.setCookie($0) }
        cookieStorage = configuration.httpCookieStorage
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    private var cookieStorage: HTTPCookieStorage?
    var cookies: [HTTPCookie] { cookieStorage?.cookies ?? [] }

    func isSameWayIn(_ server: RemoteServer, _ secret: String) -> Bool { self.server.reaches(server) && self.secret == secret }

    /// A request on a session that was told to stop is an exception that ends the app. So it is only told
    /// so when nobody uses it anymore.
    private struct Use { var requests = 0, isClosed = false }
    private let use = OSAllocatedUnfairLock(initialState: Use())

    /// The session keeps its delegate alive until it is told to stop.
    func close() {
        let isFree = use.withLock { $0.isClosed = true; return $0.requests == 0 }
        if isFree { session.invalidateAndCancel() } else { session.getAllTasks { $0.forEach { $0.cancel() } } }
    }

    private func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        let mayStart = use.withLock { use in
            if !use.isClosed { use.requests += 1 }
            return !use.isClosed
        }
        guard mayStart else { throw CancellationError() }
        defer {
            let isLast = use.withLock { $0.requests -= 1; return $0.isClosed && $0.requests == 0 }
            if isLast { session.invalidateAndCancel() }
        }
        return try await session.data(for: request)
    }

    // MARK: - Requests

    func signIn() async throws {
        guard !server.usesAPIKey, !server.user.isEmpty || !secret.isEmpty else { return }
        do {
            let answer = try await post("auth/login", ["username": server.user, "password": secret])
            // Versions before 5.2 say so in words, with status 200.
            if String(decoding: answer, as: UTF8.self) == "Fails." { throw RemoteError.wrongPassword }
        } catch RemoteError.refused(401, _) {
            throw RemoteError.wrongPassword
        } catch RemoteError.needsSignIn {
            throw RemoteError.banned   // the only thing 403 means here
        }
    }

    func get(_ path: String, _ fields: [String: String] = [:]) async throws -> Data {
        var request = URLRequest(url: try url(path))
        if !fields.isEmpty { request.url?.append(queryItems: fields.map { URLQueryItem(name: $0.key, value: $0.value) }) }
        return try await send(request)
    }

    func post(_ path: String, _ fields: [String: String]) async throws -> Data {
        var request = URLRequest(url: try url(path))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(fields.map { "\(Self.escape($0.key))=\(Self.escape($0.value))" }.joined(separator: "&").utf8)
        return try await send(request)
    }

    func upload(_ path: String, fields: [String: String], file: (name: String, data: Data)?) async throws -> Data {
        let boundary = "SwiftTorrent-\(UUID().uuidString)"
        var body = Data()
        for (name, value) in fields {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
        }
        if let file {
            let name = file.name.filter { $0 != "\"" && $0 != "\\" && !$0.isNewline }
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"torrents\"; filename=\"\(name)\"\r\nContent-Type: application/x-bittorrent\r\n\r\n".utf8))
            body.append(file.data)
            body.append(Data("\r\n".utf8))
        }
        body.append(Data("--\(boundary)--\r\n".utf8))
        var request = URLRequest(url: try url(path))
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return try await send(request)
    }

    func object(_ path: String, _ fields: [String: String] = [:]) async throws -> [String: Any] {
        guard let object = try JSONSerialization.jsonObject(with: await get(path, fields)) as? [String: Any] else { throw RemoteError.notQBittorrent }
        return object
    }

    func array(_ path: String, _ fields: [String: String] = [:]) async throws -> [Any] {
        guard let array = try JSONSerialization.jsonObject(with: await get(path, fields)) as? [Any] else { throw RemoteError.notQBittorrent }
        return array
    }

    func text(_ path: String) async throws -> String { String(decoding: try await get(path), as: UTF8.self) }

    private func url(_ path: String) throws -> URL {
        guard let url = server.url else { throw RemoteError.badAddress }
        return url.appending(path: "api/v2/" + path)
    }

    private func send(_ request: URLRequest) async throws -> Data {
        var request = request
        if server.usesAPIKey { request.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization") }
        let data: Data, response: URLResponse
        do {
            (data, response) = try await self.data(for: request)
        } catch let error as CancellationError {
            throw error
        } catch let error as URLError where error.code == .cancelled {
            if let refusedCertificate { throw RemoteError.untrustedCertificate(refusedCertificate) }
            throw CancellationError()
        } catch {
            if let refusedCertificate { throw RemoteError.untrustedCertificate(refusedCertificate) }
            throw RemoteError.unreachable(error.localizedDescription)
        }
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw RemoteError.notQBittorrent }
        switch status {
        case 200..<300: return data
        case 300..<400: throw RemoteError.redirected((response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Location") ?? "another address")
        case 401 where server.usesAPIKey, 403 where server.usesAPIKey: throw RemoteError.wrongKey
        case 403: throw RemoteError.needsSignIn
        default:
            // Its messages are short lines; anything else is the page of some other program.
            let text = String(decoding: data.prefix(301), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw RemoteError.refused(status, text.count > 300 || text.hasPrefix("<") || text.hasPrefix("{") ? "" : text)
        }
    }

    private static func escape(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")) ?? ""
    }

    // MARK: - URLSessionTaskDelegate

    /// Following one would send the password to an address nobody typed.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust, !SecTrustEvaluateWithError(trust, nil),
              let certificate = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        let fingerprint = SHA256.hash(data: SecCertificateCopyData(certificate) as Data).map { String(format: "%02X", $0) }.joined(separator: ":")
        if fingerprint == server.trustedCertificate {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            refusedCertificate = fingerprint
            completionHandler(.cancelAuthenticationChallenge, nil)
        }
    }
}
