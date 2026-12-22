import Foundation
import Network
import Security

struct HTTPRequest {
    var method = "GET"
    var path = "/"
    /// The part after "?", still encoded.
    var query = ""
    var headers: [String: String] = [:]   // names in lower case
    var body = Data()
    var remoteAddress = ""

    /// Fields of the address or, for a POST, of the form in the body.
    var fields: [String: String] {
        var result = Self.decode(query)
        if headers["content-type"]?.lowercased().hasPrefix("application/x-www-form-urlencoded") == true {
            result.merge(Self.decode(String(decoding: body, as: UTF8.self))) { $1 }
        }
        for part in parts where part.fileName == nil { result[part.name] = String(decoding: part.data, as: UTF8.self) }
        return result
    }

    struct Part { var name: String; var fileName: String?; var data: Data }

    /// What a multipart form contains, files included.
    var parts: [Part] {
        guard let type = headers["content-type"], type.lowercased().hasPrefix("multipart/form-data"),
              let boundary = RSSRule.search("boundary=\"?([^\";]+)", in: type)?.last else { return [] }
        let separator = Data("--\(boundary)".utf8), gap = Data("\r\n\r\n".utf8)
        var result: [Part] = [], position = body.startIndex
        while let start = body.range(of: separator, in: position..<body.endIndex),
              let end = body.range(of: separator, in: start.upperBound..<body.endIndex) {
            position = end.lowerBound
            guard let split = body.range(of: gap, in: start.upperBound..<end.lowerBound) else { continue }
            let head = String(decoding: body[start.upperBound..<split.lowerBound], as: UTF8.self)
            guard let name = RSSRule.search("[; ]name=\"([^\"]*)\"", in: head)?.last else { continue }
            let last = max(split.upperBound, end.lowerBound - 2)   // the line break before the separator
            result.append(Part(name: name, fileName: RSSRule.search("filename=\"([^\"]*)\"", in: head)?.last, data: Data(body[split.upperBound..<last])))
        }
        return result
    }

    static func decode(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for pair in text.split(separator: "&") {
            let sides = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                .map { $0.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? "" }
            result[sides[0]] = sides.count > 1 ? sides[1] : ""
        }
        return result
    }
}

struct HTTPResponse {
    var status = 200
    var type = "text/plain; charset=utf-8"
    var headers: [String: String] = [:]
    var body = Data()

    static func text(_ text: String, status: Int = 200) -> HTTPResponse { HTTPResponse(status: status, body: Data(text.utf8)) }
    static func json(_ object: Any) -> HTTPResponse {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.fragmentsAllowed])) ?? Data("null".utf8)
        return HTTPResponse(type: "application/json", body: data)
    }

    static let reasons = [200: "OK", 204: "No Content", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found",
                          405: "Method Not Allowed", 409: "Conflict", 413: "Content Too Large", 415: "Unsupported Media Type", 500: "Internal Server Error"]

    func data(keepAlive: Bool, omitsBody: Bool) -> Data {
        var head = "HTTP/1.1 \(status) \(Self.reasons[status] ?? "Error")\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nConnection: \(keepAlive ? "keep-alive" : "close")\r\n"
        // A line break in a value would start a header of its own.
        for (name, value) in headers { head += "\(name): \(value.filter { !$0.isNewline })\r\n" }
        return Data((head + "\r\n").utf8) + (omitsBody ? Data() : body)
    }
}

/// A small HTTP/1.1 server: enough for the web interface and the tracker.
final class HTTPServer: @unchecked Sendable {
    typealias Handler = @Sendable (HTTPRequest) async -> HTTPResponse

    private let listener: NWListener
    private let queue = DispatchQueue(label: "qBittorrentSwift.http")
    private let handler: Handler
    /// How large a request's body may be, decided from its headers alone.
    private let bodyLimit: @Sendable (HTTPRequest) async -> Int
    private var open = 0
    private static let maxConnections = 200, maxHeader = 64 * 1024

    /// address "" = every address this Mac has.
    init(address: String, port: Int, identity: SecIdentity? = nil, bodyLimit: @escaping @Sendable (HTTPRequest) async -> Int, handler: @escaping Handler) throws {
        guard let port = NWEndpoint.Port(rawValue: UInt16(clamping: port)), port.rawValue > 0 else { throw CocoaError(.featureUnsupported) }
        var tls: NWProtocolTLS.Options?
        if let identity, let local = sec_identity_create(identity) {
            let options = NWProtocolTLS.Options()
            sec_protocol_options_set_local_identity(options.securityProtocolOptions, local)
            sec_protocol_options_set_min_tls_protocol_version(options.securityProtocolOptions, .TLSv12)
            tls = options
        }
        let parameters = NWParameters(tls: tls)
        parameters.allowLocalEndpointReuse = true
        if address.isEmpty {
            listener = try NWListener(using: parameters, on: port)
        } else {
            parameters.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(address), port: port)
            listener = try NWListener(using: parameters)
        }
        self.handler = handler
        self.bodyLimit = bodyLimit
    }

    func start(onState: @escaping @Sendable (String?) -> Void) {
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready: onState(nil)
            case .failed(let error), .waiting(let error): onState(error.localizedDescription)
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        listener.start(queue: queue)
    }

    func stop() { listener.cancel() }

    private func accept(_ connection: NWConnection) {
        guard open < Self.maxConnections else { connection.cancel(); return }
        open += 1
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .waiting: connection.cancel()
            case .cancelled: self?.open -= 1   // on the queue, like everything that changes it
            default: break
            }
        }
        connection.start(queue: queue)
        Task { [weak self] in
            await self?.serve(connection)
            connection.cancel()
        }
    }

    private func serve(_ connection: NWConnection) async {
        var address = ""
        if case .hostPort(let host, _) = connection.endpoint {
            address = "\(host)".split(separator: "%").first.map(String.init) ?? ""
            if address.hasPrefix("::ffff:") { address = String(address.dropFirst(7)) }
        }
        var buffer = Data()
        while true {
            // Someone who connects and says nothing is let go after a while.
            let timeout = Task { try await Task.sleep(for: .seconds(60)); connection.cancel() }
            defer { timeout.cancel() }
            var headEnd = buffer.range(of: Data("\r\n\r\n".utf8))
            while headEnd == nil {
                guard buffer.count < Self.maxHeader, let more = await receive(connection) else { return }
                buffer.append(more)
                headEnd = buffer.range(of: Data("\r\n\r\n".utf8))
            }
            guard let headEnd, var request = Self.parse(buffer[..<headEnd.lowerBound]) else {
                await send(HTTPResponse.text("Bad Request", status: 400).data(keepAlive: false, omitsBody: false), connection)
                return
            }
            request.remoteAddress = address
            buffer = Data(buffer[headEnd.upperBound...])
            guard request.headers["transfer-encoding"] == nil, let length = Int(request.headers["content-length"] ?? "0"), length >= 0 else {
                await send(HTTPResponse.text("Bad Request", status: 400).data(keepAlive: false, omitsBody: false), connection)
                return
            }
            let limit = await bodyLimit(request)
            guard length <= limit else {
                await send(HTTPResponse.text("Too Large", status: 413).data(keepAlive: false, omitsBody: false), connection)
                return
            }
            if request.headers["expect"]?.lowercased() == "100-continue" { await send(Data("HTTP/1.1 100 Continue\r\n\r\n".utf8), connection) }
            while buffer.count < length {
                guard let more = await receive(connection) else { return }
                buffer.append(more)
            }
            request.body = Data(buffer.prefix(length))
            buffer = Data(buffer.dropFirst(length))
            timeout.cancel()
            let keepAlive = request.headers["connection"]?.lowercased() != "close"
            let response = await handler(request)
            await send(response.data(keepAlive: keepAlive, omitsBody: request.method == "HEAD"), connection)
            if !keepAlive { return }
        }
    }

    private static func parse(_ data: Data) -> HTTPRequest? {
        let lines = String(decoding: data, as: UTF8.self).components(separatedBy: "\r\n")
        let first = lines[0].split(separator: " ")
        guard first.count == 3, first[2].hasPrefix("HTTP/1.") else { return nil }
        var request = HTTPRequest()
        request.method = String(first[0])
        let target = first[1].split(separator: "?", maxSplits: 1)
        guard let path = target.first.flatMap({ String($0).removingPercentEncoding }), path.hasPrefix("/") else { return nil }
        request.path = path
        request.query = target.count > 1 ? String(target[1]) : ""
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            request.headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        return request
    }

    private func receive(_ connection: NWConnection) async -> Data? {
        await withCheckedContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { data, _, _, _ in
                continuation.resume(returning: data?.isEmpty == false ? data : nil)
            }
        }
    }

    private func send(_ data: Data, _ connection: NWConnection) async {
        await withCheckedContinuation { continuation in
            connection.send(content: data, completion: .contentProcessed { _ in continuation.resume() })
        }
    }
}
