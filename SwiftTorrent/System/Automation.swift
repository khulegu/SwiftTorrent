import AppKit

/// A folder whose torrent files are added by themselves.
struct WatchedFolder: Codable, Identifiable, Hashable {
    var path: String
    /// Look in the folders inside it too.
    var isRecursive = false
    /// "" = the usual download folder.
    var savePath = ""
    var category = ""

    var id: String { path }

    static var all: [WatchedFolder] {
        get { (UserDefaults.standard.data(forKey: "watchedFolders")).flatMap { try? JSONDecoder().decode([WatchedFolder].self, from: $0) } ?? [] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "watchedFolders") }
    }
}

/// What the Mac does when nothing is downloading any more.
enum WhenDone: String, CaseIterable, Identifiable {
    case nothing, quit, sleep, shutDown
    var id: String { rawValue }
    var label: String {
        switch self {
        case .nothing: "Do Nothing"
        case .quit: "Quit SwiftTorrent"
        case .sleep: "Sleep"
        case .shutDown: "Shut Down"
        }
    }

    @MainActor
    func perform() {
        // An open dialog, also the clock's own while it closes, keeps an app from quitting, and
        // that would stop the shutdown too. Nobody is there to close it.
        if self == .quit || self == .shutDown { NSApp.windows.forEach { $0.preventsApplicationTerminationWhenModal = false } }
        switch self {
        case .nothing: break
        case .quit: NSApp.terminate(nil)
        case .sleep: Automation.run("/usr/bin/pmset", ["sleepnow"])
        case .shutDown:
            // macOS asks once whether the app may control System Events.
            Automation.run("/usr/bin/osascript", ["-e", "tell application \"System Events\" to shut down"])
        }
    }
}

/// Things that happen by themselves when torrents come and go.
@MainActor
enum Automation {
    /// The programs that are still at work on a torrent, by hash. Its files have to stay until they end.
    private static var programs: [String: Int] = [:]

    static func isBusy(with hash: String) -> Bool { programs[hash] != nil }

    static func torrentAdded(_ torrent: Torrent) {
        if let command = TorrentSettings.runOnAdded { run(command, for: torrent) }
    }

    static func torrentFinished(_ torrent: Torrent, data: Data?) {
        if let folder = TorrentSettings.copyFinishedPath { save(data, of: torrent, in: folder) }
        if let command = TorrentSettings.runOnFinished { run(command, for: torrent) }
        if TorrentSettings.flag("mailEnabled", false) { Mailer.sendFinished(torrent) }
    }

    /// A magnet link has no torrent file until its metadata has arrived, so this comes separately.
    static func metadataKnown(_ torrent: Torrent, data: Data?) {
        if let folder = TorrentSettings.copyTorrentPath { save(data, of: torrent, in: folder) }
    }

    private static func save(_ data: Data?, of torrent: Torrent, in folder: String) {
        guard let data else { return }
        let name = torrent.name.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        let url = URL(fileURLWithPath: folder)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try? data.write(to: url.appendingPathComponent(name + ".torrent"))
    }

    // MARK: Programs

    /// The placeholders in a command, as in qBittorrent.
    static let placeholders: [(String, String)] = [
        ("%N", "Name"), ("%L", "Category"), ("%G", "Tags, separated by commas"), ("%F", "Path of the content"),
        ("%R", "Path of its folder"), ("%D", "Save path"), ("%C", "Number of files"), ("%Z", "Size in bytes"),
        ("%T", "Current tracker"), ("%I", "Info hash v1"), ("%J", "Info hash v2"), ("%K", "Torrent ID")
    ]

    /// Splits the command into words first and fills in the placeholders after that, without a
    /// shell. A torrent's name comes from a stranger, so it must never be read as a command.
    static func arguments(_ command: String, for torrent: Torrent) -> [String] {
        let content = torrent.contentPath
        let isFolder = torrent.fileCount > 1 && !torrent.contentName.isEmpty
        let values = ["N": torrent.name, "L": torrent.category, "G": torrent.tags.joined(separator: ","),
                      "F": content, "R": isFolder ? content : "", "D": torrent.savePath,
                      "C": String(torrent.fileCount), "Z": String(torrent.size), "T": torrent.currentTracker,
                      "I": torrent.infoHashV1.isEmpty ? "-" : torrent.infoHashV1,
                      "J": torrent.infoHashV2.isEmpty ? "-" : torrent.infoHashV2, "K": torrent.hash]
        return split(command).map { word in
            var result = "", rest = Substring(word)
            while let percent = rest.firstIndex(of: "%") {
                result += rest[..<percent]
                rest = rest[rest.index(after: percent)...]
                if let letter = rest.first, let value = values[String(letter)] {
                    result += value
                    rest = rest.dropFirst()
                } else {
                    result += "%"
                }
            }
            return result + rest
        }
    }

    /// Words are separated by spaces; quotes keep several together.
    static func split(_ command: String) -> [String] {
        var words: [String] = [], word = "", quote: Character?, started = false
        for character in command {
            if let open = quote {
                if character == open { quote = nil } else { word.append(character) }
            } else if character == "\"" || character == "'" {
                quote = character
                started = true
            } else if character.isWhitespace {
                if started || !word.isEmpty { words.append(word) }
                word = ""
                started = false
            } else {
                word.append(character)
            }
        }
        if started || !word.isEmpty { words.append(word) }
        return words
    }

    private static func run(_ command: String, for torrent: Torrent) {
        var words = arguments(command, for: torrent)
        guard !words.isEmpty else { return }
        var program = (words.removeFirst() as NSString).expandingTildeInPath
        // An app or a bare command name works as well as a full path.
        if program.hasSuffix(".app") { words = ["-a", program] + words; program = "/usr/bin/open" }
        if !program.hasPrefix("/") { words.insert(program, at: 0); program = "/usr/bin/env" }
        AppModel.shared.log("Running \(([program] + words).joined(separator: " "))", .info)
        let hash = torrent.hash
        programs[hash, default: 0] += 1
        func ended() { programs[hash] = programs[hash].flatMap { $0 > 1 ? $0 - 1 : nil } }
        guard !run(program, words, ended: ended) else { return }
        ended()
        AppModel.shared.log("Couldn\u{2019}t run \(program).", .warning)
    }

    @discardableResult
    static func run(_ program: String, _ arguments: [String], ended: (@MainActor () -> Void)? = nil) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        if let ended { process.terminationHandler = { _ in Task { @MainActor in ended() } } }
        do { try process.run(); return true } catch { return false }
    }
}

/// Sends the "finished" email. curl, which every Mac has, speaks to mail servers.
enum Mailer {
    static let passwordItem = "mail"

    static func sendFinished(_ torrent: Torrent) {
        let time = Format.eta(torrent.activeTime)
        send(subject: "Finished: \(torrent.name)",
             body: "\(torrent.name) has finished downloading.\n\nSize: \(Format.size(torrent.size))\nTime: \(time)\nSaved in: \(torrent.savePath)\n") { error in
            if let error { AppModel.shared.log("The email couldn\u{2019}t be sent. \(error)", .warning) }
        }
    }

    static func send(subject: String, body: String, completion: @escaping @MainActor (String?) -> Void) {
        let from = TorrentSettings.text("mailFrom"), to = TorrentSettings.text("mailTo"), server = TorrentSettings.text("mailServer")
        guard !from.isEmpty, !to.isEmpty, !server.isEmpty else {
            Task { @MainActor in completion("The addresses or the server are missing.") }
            return
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, d MMM yyyy HH:mm:ss Z"
        // A name with a line break in it must not add headers of its own.
        let title = subject.components(separatedBy: .newlines).joined(separator: " ")
        let message = """
        From: SwiftTorrent <\(from)>
        To: \(to)
        Subject: =?utf-8?B?\(Data(title.utf8).base64EncodedString())?=
        Date: \(formatter.string(from: .now))
        MIME-Version: 1.0
        Content-Type: text/plain; charset=utf-8
        Content-Transfer-Encoding: base64

        \(Data(body.utf8).base64EncodedString(options: .lineLength76Characters))
        """.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\r\n")

        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? Data(message.utf8).write(to: file)

        func quoted(_ text: String) -> String { "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
        let secure = TorrentSettings.flag("mailSSL", true)
        var configuration = ["url = \(quoted((secure ? "smtps://" : "smtp://") + server))", "mail-from = \(quoted(from))",
                             "upload-file = \(quoted(file.path))", "max-time = 60", "silent", "show-error"]
        configuration += to.split(separator: ",").map { "mail-rcpt = \(quoted($0.trimmingCharacters(in: .whitespaces)))" }
        // Without SSL from the start, the connection still has to be made secure before a password is sent.
        if !secure { configuration.append(TorrentSettings.flag("mailLogin", false) ? "ssl-reqd" : "ssl") }
        if TorrentSettings.flag("mailLogin", false) {
            configuration.append("user = \(quoted(TorrentSettings.text("mailUser") + ":" + (Keychain.password(passwordItem) ?? "")))")
        }

        // The settings go in through a pipe: arguments can be seen by every program on the Mac.
        let process = Process(), input = Pipe(), errors = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        process.arguments = ["--disable", "--config", "-"]
        process.standardInput = input
        process.standardError = errors
        process.standardOutput = FileHandle.nullDevice
        process.terminationHandler = { process in
            let text = String(data: errors.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            try? FileManager.default.removeItem(at: file)
            Task { @MainActor in completion(process.terminationStatus == 0 ? nil : text.trimmingCharacters(in: .whitespacesAndNewlines)) }
        }
        do {
            try process.run()
            input.fileHandleForWriting.write(Data(configuration.joined(separator: "\n").utf8))
            try? input.fileHandleForWriting.close()
        } catch {
            Task { @MainActor in completion(error.localizedDescription) }
        }
    }
}

/// Looks in the watched folders every few seconds.
@MainActor
final class FolderWatcher {
    /// A file is added once its size has stopped changing, so a half-copied one is left alone.
    private var sizes: [String: Int] = [:]
    private var failed: Set<String> = []

    func check(add: (URL, WatchedFolder) -> Bool) {
        var seen: [String: Int] = [:]
        for folder in WatchedFolder.all {
            for file in files(in: folder) {
                let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                seen[file.path] = size
                guard size > 0, sizes[file.path] == size, !failed.contains(file.path) else { continue }
                if add(file, folder) { try? FileManager.default.trashItem(at: file, resultingItemURL: nil) } else { failed.insert(file.path) }
            }
        }
        sizes = seen
        failed.formIntersection(seen.keys)
    }

    private func files(in folder: WatchedFolder) -> [URL] {
        let root = URL(fileURLWithPath: folder.path)
        let options: FileManager.DirectoryEnumerationOptions = [.skipsHiddenFiles, .skipsPackageDescendants]
        let all: [URL]
        if folder.isRecursive {
            all = (FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey], options: options)?.allObjects as? [URL]) ?? []
        } else {
            all = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.fileSizeKey], options: options)) ?? []
        }
        return all.filter { ["torrent", "magnet"].contains($0.pathExtension.lowercased()) }
    }
}
