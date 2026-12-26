import Foundation

/// Turns a torrent's flat file list ("Root/Sub/file.ext") into the tree the Content tab shows.
/// Files carry their real numbers, folders the sums of what is in them. The ids stay the same
/// from one build to the next, so the outline keeps its selection and its open folders.
struct FileTree {
    struct Entry {
        var index: Int
        var path: String
        var size: Int64
        var progress: Double
        var priority: FilePriority
        var availability = 0.0
    }

    private(set) var roots: [TorrentFile] = []
    private var fileIDs: [Int: TorrentFile.ID] = [:]
    private var folderIDs: [String: TorrentFile.ID] = [:]
    private var covered: [TorrentFile.ID: [Int]] = [:]

    /// The files a row stands for: itself, or everything in the folder.
    func indices(of id: TorrentFile.ID) -> [Int] { covered[id] ?? [] }

    func file(_ id: TorrentFile.ID) -> TorrentFile? {
        func search(_ files: [TorrentFile]) -> TorrentFile? {
            for file in files {
                if file.id == id { return file }
                if let children = file.children, let found = search(children) { return found }
            }
            return nil
        }
        return search(roots)
    }

    private final class Node {
        let name: String
        let path: String
        var entry: Entry?
        var children: [String: Node] = [:]
        var order: [String] = []
        init(name: String, path: String) { self.name = name; self.path = path }
    }

    mutating func update(_ entries: [Entry]) {
        let root = Node(name: "", path: "")
        for entry in entries {
            var node = root
            var path = ""
            for component in entry.path.split(separator: "/").map(String.init) {
                path = path.isEmpty ? component : path + "/" + component
                if let existing = node.children[component] {
                    node = existing
                } else {
                    let child = Node(name: component, path: path)
                    node.children[component] = child
                    node.order.append(component)
                    node = child
                }
            }
            if node !== root { node.entry = entry }
        }
        covered = [:]
        roots = root.order.compactMap { root.children[$0] }.map { convert($0) }
    }

    private mutating func convert(_ node: Node) -> TorrentFile {
        if let entry = node.entry {
            let id = fileIDs[entry.index] ?? UUID()
            fileIDs[entry.index] = id
            covered[id] = [entry.index]
            return TorrentFile(id: id, name: node.name, size: entry.size, progress: entry.progress,
                               priority: entry.priority, isDirectory: false,
                               children: nil, relativePath: node.path,
                               isSelected: entry.priority != .skip, availability: entry.availability)
        }
        let kids = node.order.compactMap { node.children[$0] }.map { convert($0) }
        let id = folderIDs[node.path] ?? UUID()
        folderIDs[node.path] = id
        covered[id] = kids.flatMap { covered[$0.id] ?? [] }
        let size = kids.reduce(Int64(0)) { $0 + $1.size }
        func average(_ value: (TorrentFile) -> Double) -> Double {
            size > 0 ? kids.reduce(0.0) { $0 + Double($1.size) * value($1) } / Double(size) : 0
        }
        let first = kids.first?.priority ?? .normal
        return TorrentFile(id: id, name: node.name, size: size, progress: average(\.progress),
                           priority: kids.allSatisfy { $0.priority == first } ? first : .normal,
                           isDirectory: true, children: kids, relativePath: node.path,
                           isSelected: kids.allSatisfy(\.isSelected), availability: average(\.availability))
    }
}
