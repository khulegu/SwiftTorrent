import Foundation
import Observation
import Security

/// Control from a browser or from programs that know qBittorrent's Web API. Off by default, and
/// it only starts once a password is set.
@MainActor
@Observable
final class WebInterface {
    static let certificateItem = "web-certificate", apiKeyItem = "web-api-key"

    /// Why it isn't running, for Settings.
    private(set) var problem: String?
    private(set) var isRunning = false

    @ObservationIgnored private unowned let model: AppModel
    @ObservationIgnored private var server: HTTPServer?
    @ObservationIgnored private var applied: [String] = []
    @ObservationIgnored private var sessions: [String: Date] = [:]          // id → last used
    @ObservationIgnored private var failures: [String: (count: Int, until: Date)] = [:]
    @ObservationIgnored private lazy var api = WebAPI(model: model)

    init(model: AppModel) { self.model = model }

    /// Starts, stops or restarts it to match Settings.
    func reload() {
        let keys = ["webEnabled", "webEverywhere", "webPort", "webPassword", "webHTTPS", "webCertificate"]
        let wanted = keys.map { UserDefaults.standard.object(forKey: $0).map { "\($0)" } ?? "" }
        guard wanted != applied else { return }
        applied = wanted
        server?.stop()
        server = nil
        isRunning = false
        problem = nil
        sessions = [:]
        guard TorrentSettings.flag("webEnabled", false) else { return }
        guard !TorrentSettings.text("webPassword").isEmpty else { problem = "Set a password first."; return }
        var identity: SecIdentity?
        if TorrentSettings.flag("webHTTPS", false) {
            identity = Self.identity()
            guard identity != nil else { problem = "The certificate can\u{2019}t be opened. Check the file and its password."; return }
        }
        do {
            let new = try HTTPServer(address: TorrentSettings.flag("webEverywhere", false) ? "" : "127.0.0.1", port: TorrentSettings.number("webPort", 8080), identity: identity,
                                     bodyLimit: { [weak self] request in await self?.isSignedIn(request) == true ? 64 << 20 : 16 << 10 },
                                     handler: { [weak self] request in await self?.answer(request) ?? .text("", status: 500) })
            new.start { [weak self] error in
                Task { @MainActor in
                    guard let self else { return }
                    self.isRunning = error == nil
                    self.problem = error
                    self.model.log(error.map { "Web access couldn\u{2019}t start. \($0)" } ?? "Web access is on, at port \(TorrentSettings.number("webPort", 8080)).", error == nil ? .info : .warning)
                }
            }
            server = new
        } catch {
            problem = error.localizedDescription
        }
    }

    private static func identity() -> SecIdentity? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: TorrentSettings.text("webCertificate"))) else { return nil }
        var options: [CFString: Any] = [kSecImportExportPassphrase: Keychain.password(certificateItem) ?? ""]
        if #available(macOS 15, *) { options[kSecImportToMemoryOnly] = true }
        var items: CFArray?
        guard SecPKCS12Import(data as CFData, options as CFDictionary, &items) == errSecSuccess,
              let first = (items as? [[String: Any]])?.first, let identity = first[kSecImportItemIdentity as String] else { return nil }
        return (identity as! SecIdentity)
    }

    // MARK: Requests

    private func answer(_ request: HTTPRequest) async -> HTTPResponse {
        var response = await route(request)
        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["X-Frame-Options"] = "SAMEORIGIN"
        response.headers["Referrer-Policy"] = "same-origin"
        response.headers["Cache-Control"] = "no-store"
        if ownPage { response.headers["Content-Security-Policy"] = "default-src 'self'; frame-ancestors 'self'; form-action 'self'" }
        for line in TorrentSettings.lines("webHeaders") {
            let sides = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if sides.count == 2 { response.headers[sides[0]] = sides[1] }
        }
        return response
    }

    private var ownPage: Bool { TorrentSettings.text("webFolder").isEmpty || !TorrentSettings.flag("webFolderEnabled", false) }

    private func route(_ request: HTTPRequest) async -> HTTPResponse {
        guard hasTrustedHost(request), isSameSite(request) else { return .text("Unauthorized", status: 401) }
        if request.path == "/api/v2/auth/login" { return signIn(request) }
        let signedIn = isSignedIn(request)
        if request.path.hasPrefix("/api/v2/") {
            guard signedIn else { return .text("Forbidden", status: 403) }
            let name = String(request.path.dropFirst("/api/v2/".count))
            if name == "auth/logout" {
                if let id = cookie(request) { sessions[id] = nil }
                return .text("")
            }
            guard !WebAPI.changes(name) || request.method == "POST" else { return .text("Method Not Allowed", status: 405) }
            return await api.answer(name, request)
        }
        guard request.method == "GET" || request.method == "HEAD" else { return .text("Method Not Allowed", status: 405) }
        return file(request.path, signedIn: signedIn)
    }

    /// A web page elsewhere can point its own name at this Mac and talk to it that way. Only
    /// plain addresses and the names from Settings are answered.
    private func hasTrustedHost(_ request: HTTPRequest) -> Bool {
        guard let host = request.headers["host"], let name = URLComponents(string: "http://\(host)")?.host?.lowercased() else { return false }
        let bare = name.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if bare == "localhost" || bare.contains(":") || bare.range(of: "^[0-9.]+$", options: .regularExpression) != nil { return true }
        return TorrentSettings.text("webHosts").lowercased().split(whereSeparator: { ",; \n".contains($0) }).contains { allowed in
            allowed == "*" || allowed == bare || (allowed.hasPrefix("*.") && bare.hasSuffix(allowed.dropFirst()))
        }
    }

    /// Another site must not be able to send commands from the browser of someone signed in.
    private func isSameSite(_ request: HTTPRequest) -> Bool {
        guard let origin = request.headers["origin"] ?? request.headers["referer"] else { return true }
        guard let from = URLComponents(string: origin), let to = URLComponents(string: "http://" + (request.headers["host"] ?? "")) else { return false }
        return from.host?.lowercased() == to.host?.lowercased() && (from.port ?? (from.scheme == "https" ? 443 : 80)) == (to.port ?? (TorrentSettings.flag("webHTTPS", false) ? 443 : 80))
    }

    // MARK: Signing in

    private var cookieName: String { "SID" }

    private func cookie(_ request: HTTPRequest) -> String? {
        request.headers["cookie"]?.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
            .first { $0.hasPrefix(cookieName + "=") }.map { String($0.dropFirst(cookieName.count + 1)) }
    }

    private func isSignedIn(_ request: HTTPRequest) -> Bool {
        if let header = request.headers["authorization"], header.hasPrefix("Bearer "), !isBanned(request.remoteAddress) {
            let key = Keychain.password(Self.apiKeyItem) ?? ""
            if key.count >= 20, Self.isSame(String(header.dropFirst(7)), key) { return true }
            noteFailure(request.remoteAddress)
            return false
        }
        if TorrentSettings.flag("webTrustLocal", false), ["127.0.0.1", "::1"].contains(request.remoteAddress) { return true }
        let lifetime = TimeInterval(max(60, TorrentSettings.number("webSessionSeconds", 3600)))
        sessions = sessions.filter { $0.value > .now.addingTimeInterval(-lifetime) }
        guard let id = cookie(request), sessions[id] != nil else { return false }
        sessions[id] = .now
        return true
    }

    private static func isSame(_ a: String, _ b: String) -> Bool {
        let (a, b) = (Array(a.utf8), Array(b.utf8))
        return a.count == b.count && zip(a, b).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }

    private func isBanned(_ address: String) -> Bool {
        guard let failure = failures[address] else { return false }
        return failure.count >= max(1, TorrentSettings.number("webBanAfter", 5)) && failure.until > .now
    }

    private func noteFailure(_ address: String) {
        failures = failures.filter { $0.value.until > .now }
        let count = (failures[address]?.count ?? 0) + 1
        failures[address] = (count, .now.addingTimeInterval(TimeInterval(max(1, TorrentSettings.number("webBanSeconds", 3600)))))
        model.log("Web access: wrong sign-in from \(address).", .warning)
    }

    private func signIn(_ request: HTTPRequest) -> HTTPResponse {
        guard request.method == "POST" else { return .text("Method Not Allowed", status: 405) }
        guard !isBanned(request.remoteAddress) else { return .text("Your IP address has been banned after too many failed authentication attempts.", status: 403) }
        let fields = request.fields, user = TorrentSettings.text("webUser")
        // The password is checked even when the name is wrong, so both take as long.
        let isPassword = PasswordHash.matches(fields["password"] ?? "", TorrentSettings.text("webPassword"))
        guard isPassword, (fields["username"] ?? "") == (user.isEmpty ? "admin" : user) else {
            noteFailure(request.remoteAddress)
            return .text("Fails.")
        }
        failures[request.remoteAddress] = nil
        var bytes = Data(count: 32)
        _ = bytes.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 32, $0.baseAddress!) }
        let id = bytes.map { String(format: "%02x", $0) }.joined()
        sessions[id] = .now
        model.log("Web access: signed in from \(request.remoteAddress).", .info)
        var response = HTTPResponse.text("Ok.")
        response.headers["Set-Cookie"] = "\(cookieName)=\(id); HttpOnly; SameSite=Strict; Path=/" + (TorrentSettings.flag("webHTTPS", false) ? "; Secure" : "")
        return response
    }

    // MARK: Pages

    private static let types = ["html": "text/html; charset=utf-8", "js": "text/javascript; charset=utf-8", "mjs": "text/javascript; charset=utf-8",
                                "css": "text/css; charset=utf-8", "json": "application/json", "svg": "image/svg+xml", "png": "image/png", "jpg": "image/jpeg",
                                "ico": "image/x-icon", "gif": "image/gif", "webp": "image/webp", "woff": "font/woff", "woff2": "font/woff2",
                                "ttf": "font/ttf", "webmanifest": "application/manifest+json", "txt": "text/plain; charset=utf-8", "map": "application/json"]

    private func file(_ path: String, signedIn: Bool) -> HTTPResponse {
        let path = path == "/" ? "/index.html" : path
        if ownPage {
            guard let name = ["/index.html": "web_index.html", "/web_app.js": "web_app.js", "/web_style.css": "web_style.css"][path],
                  let url = Bundle.main.url(forResource: name, withExtension: nil), let data = try? Data(contentsOf: url) else { return .text("Not Found", status: 404) }
            return HTTPResponse(type: Self.types[(name as NSString).pathExtension] ?? "", body: data)
        }
        // Laid out like qBittorrent's: "private" is for people who are signed in.
        let root = URL(fileURLWithPath: TorrentSettings.text("webFolder")).appendingPathComponent(signedIn ? "private" : "public").resolvingSymlinksInPath()
        let url = root.appendingPathComponent(path).resolvingSymlinksInPath()
        guard url.path.hasPrefix(root.path + "/"), let data = try? Data(contentsOf: url) else { return .text("Not Found", status: 404) }
        return HTTPResponse(type: Self.types[url.pathExtension.lowercased()] ?? "application/octet-stream", body: data)
    }

    static func newAPIKey() -> String {
        var bytes = Data(count: 24)
        _ = bytes.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 24, $0.baseAddress!) }
        return "st_" + bytes.map { String(format: "%02x", $0) }.joined()
    }
}
