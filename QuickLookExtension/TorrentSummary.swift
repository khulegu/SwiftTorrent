import Foundation

/// What a .torrent file says about its contents, read without the torrent engine. The file can
/// come from anywhere, so nothing in it is trusted: not the lengths, the depth or the names.
struct TorrentSummary {
    struct Item: Identifiable {
        let id: Int
        let name: String
        let size: Int64
        /// Nil for a file.
        let children: [Item]?
    }

    let name: String
    let items: [Item]
    let size: Int64
    let fileCount: Int
    /// The host names, in the order of the file, each once.
    let trackers: [String]
    let comment: String
    let created: Date?
    let isPrivate: Bool

    enum Failure: Error { case notATorrent }

    init(contentsOf url: URL) throws {
        // The biggest real ones are some tens of MB; more than that is something else.
        guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 100 << 20 else { throw Failure.notATorrent }
        try self.init(data: Data(contentsOf: url))
    }

    init(data: Data) throws {
        guard let root = Bencode.read(data), let info = root["info"], info.isDictionary else { throw Failure.notATorrent }
        let name = (info["name.utf-8"] ?? info["name"])?.text ?? ""
        var tree = Tree()
        if let files = info["files"]?.list {
            for file in files where !Self.isPadding(file) {
                let path = (file["path.utf-8"] ?? file["path"])?.list?.compactMap(\.text) ?? []
                tree.add(path, size: file["length"]?.integer ?? 0)
            }
        } else if let length = info["length"]?.integer {
            tree.add([name], size: length)
        } else if let files = info["file tree"] {
            tree.add(files, at: [])
        }
        guard tree.fileCount > 0 else { throw Failure.notATorrent }

        self.name = name.isEmpty ? tree.root.order.first ?? "" : name
        items = tree.items()
        size = tree.size
        fileCount = tree.fileCount
        let addresses = [root["announce"]].compactMap { $0?.text } + (root["announce-list"]?.list ?? []).flatMap { ($0.list ?? []).compactMap(\.text) }
        var seen = Set<String>()
        trackers = addresses.compactMap { URLComponents(string: $0.trimmingCharacters(in: .whitespacesAndNewlines))?.host }.filter { seen.insert($0).inserted }
        comment = ((root["comment.utf-8"] ?? root["comment"])?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        created = root["creation date"]?.integer.flatMap { $0 > 0 && $0 < 32_503_680_000 ? Date(timeIntervalSince1970: Double($0)) : nil }
        isPrivate = info["private"]?.integer == 1
    }

    /// Empty space between files, which some programs write down as a file.
    private static func isPadding(_ file: Bencode) -> Bool {
        file["attr"]?.text?.contains("p") == true || file["path"]?.list?.last?.text?.hasPrefix("_____padding_file_") == true
    }

    /// Puts the flat list of paths into folders, in the order of the torrent, as the Content tab does.
    private struct Tree {
        final class Node {
            var size: Int64 = 0
            var children: [String: Node] = [:]
            var order: [String] = []
        }

        let root = Node()
        private(set) var size: Int64 = 0
        private(set) var fileCount = 0

        mutating func add(_ path: [String], size: Int64) {
            guard !path.isEmpty else { return }
            // Nobody has folders this deep; a broken file might.
            let path = path.count > 64 ? path.prefix(63) + [path.dropFirst(63).joined(separator: "/")] : path
            var node = root
            for name in path {
                if let next = node.children[name] { node = next; continue }
                let next = Node()
                node.children[name] = next
                node.order.append(name)
                node = next
            }
            node.size = max(0, size)
            self.size = self.size.addingClamped(node.size)
            fileCount += 1
        }

        /// The newer kind of torrent (v2) has folders already. A file is a folder with one nameless thing in it.
        mutating func add(_ folder: Bencode, at path: [String]) {
            for (name, value) in folder.dictionary ?? [] {
                if name.isEmpty { add(path, size: value["length"]?.integer ?? 0) } else { add(value, at: path + [name]) }
            }
        }

        func items() -> [Item] {
            var id = 0
            func make(_ node: Node) -> [Item] {
                node.order.compactMap { name in
                    guard let child = node.children[name] else { return nil }
                    id += 1
                    let own = id
                    guard !child.order.isEmpty else { return Item(id: own, name: name, size: child.size, children: nil) }
                    let children = make(child)
                    return Item(id: own, name: name, size: children.reduce(0) { $0.addingClamped($1.size) }, children: children)
                }
            }
            return make(root)
        }
    }
}

private extension Int64 {
    func addingClamped(_ other: Int64) -> Int64 {
        let (sum, isTooBig) = addingReportingOverflow(other)
        return isTooBig ? .max : sum
    }
}

/// The format of torrent files: numbers, strings, lists and dictionaries.
enum Bencode {
    case integer(Int64)
    case bytes(ArraySlice<UInt8>)
    case list([Bencode])
    /// In the order of the file.
    case dictionary([(String, Bencode)])

    subscript(key: String) -> Bencode? { dictionary?.first { $0.0 == key }?.1 }
    var isDictionary: Bool { dictionary != nil }
    var integer: Int64? { if case .integer(let value) = self { value } else { nil } }
    var text: String? { if case .bytes(let value) = self { String(decoding: value, as: UTF8.self) } else { nil } }
    var list: [Bencode]? { if case .list(let value) = self { value } else { nil } }
    var dictionary: [(String, Bencode)]? { if case .dictionary(let value) = self { value } else { nil } }

    static func read(_ data: Data) -> Bencode? {
        var reader = Reader(bytes: [UInt8](data))
        return reader.value(depth: 0)
    }

    private struct Reader {
        let bytes: [UInt8]
        var position = 0

        mutating func value(depth: Int) -> Bencode? {
            guard depth < 100, position < bytes.count else { return nil }
            switch bytes[position] {
            case UInt8(ascii: "i"):
                position += 1
                return number(until: UInt8(ascii: "e")).map(Bencode.integer)
            case UInt8(ascii: "l"):
                position += 1
                var items: [Bencode] = []
                while !isAtEnd() { guard let item = value(depth: depth + 1) else { return nil }; items.append(item) }
                return .list(items)
            case UInt8(ascii: "d"):
                position += 1
                var items: [(String, Bencode)] = []
                while !isAtEnd() {
                    guard let key = string(), let item = value(depth: depth + 1) else { return nil }
                    items.append((String(decoding: key, as: UTF8.self), item))
                }
                return .dictionary(items)
            default:
                return string().map(Bencode.bytes)
            }
        }

        /// Steps over the "e" that closes a list or a dictionary.
        private mutating func isAtEnd() -> Bool {
            guard position < bytes.count, bytes[position] == UInt8(ascii: "e") else { return false }
            position += 1
            return true
        }

        private mutating func string() -> ArraySlice<UInt8>? {
            guard let length = number(until: UInt8(ascii: ":")), length >= 0, length <= bytes.count - position else { return nil }
            defer { position += Int(length) }
            return bytes[position..<position + Int(length)]
        }

        private mutating func number(until end: UInt8) -> Int64? {
            guard position < bytes.count, let stop = bytes[position..<min(position + 21, bytes.count)].firstIndex(of: end) else { return nil }
            defer { position = stop + 1 }
            return Int64(String(decoding: bytes[position..<stop], as: UTF8.self))
        }
    }
}
