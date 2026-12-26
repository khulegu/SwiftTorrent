import AppKit
import ImageIO
import UniformTypeIdentifiers

/// The posters of the torrents. Off until switched on; then it looks up every title once, slowly,
/// and keeps the pictures on this Mac.
@MainActor @Observable
final class PosterStore {
    static let shared = PosterStore()
    /// The TMDB key in the Keychain.
    static let keyItem = "tmdbKey"

    var isOn = UserDefaults.standard.bool(forKey: "showsPosters") {
        didSet { UserDefaults.standard.set(isOn, forKey: "showsPosters") }
    }
    /// What is wrong with the TMDB key, for Settings.
    private(set) var keyProblem: PosterError?

    private struct Entry: Codable {
        /// nil: there is none, or none is wanted.
        var poster: Poster?
        var date = Date.now
        var isChosen = false

        /// A title that wasn't found may be there next week. TMDB lets nobody keep a picture for
        /// more than six months.
        var isOld: Bool {
            let days = -date.timeIntervalSinceNow / 86_400
            if poster?.source == .tmdb { return days > 150 }
            return poster == nil && !isChosen && days > 7
        }
    }

    private var entries: [String: Entry] = [:]
    @ObservationIgnored private var guesses: [String: TitleGuess?] = [:]
    @ObservationIgnored private var queue: [TitleGuess] = []
    @ObservationIgnored private var waiting: Set<String> = []
    @ObservationIgnored private var isWorking = false
    @ObservationIgnored private var restsUntil = Date.distantPast
    @ObservationIgnored private let pictures = NSCache<NSString, NSImage>()

    private static let isPreview = ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
    private static let folder = AppFolders.folder("Posters")
    private static var index: URL { folder.appendingPathComponent("index.json") }
    private static func file(_ poster: Poster) -> URL { folder.appendingPathComponent(poster.id + ".jpg") }

    private init() {
        entries = (try? JSONDecoder().decode([String: Entry].self, from: Data(contentsOf: Self.index))) ?? [:]
    }

    // MARK: - Reading

    /// The trackers of a private torrent may not want its name to be known, so it is never sent.
    static func maySend(_ torrent: Torrent) -> Bool { torrent.hasMetadata && torrent.knowsPrivacy && !torrent.isPrivate }

    func guess(_ torrent: Torrent) -> TitleGuess? {
        let icon = CategoryIcons.shared[torrent.category]
        let id = "\(icon.rawValue)|\(torrent.name)"
        if let known = guesses[id] { return known }
        let guess = TitleGuess(name: torrent.name, category: icon)
        guesses[id] = .some(guess)
        return guess
    }

    private func key(_ torrent: Torrent) -> String { guess(torrent)?.key ?? "hash|\(torrent.hash)" }

    func poster(for torrent: Torrent) -> Poster? { isOn ? entries[key(torrent)]?.poster : nil }

    func picture(_ poster: Poster) -> NSImage? {
        if let known = pictures.object(forKey: poster.id as NSString) { return known }
        guard let image = NSImage(contentsOf: Self.file(poster)) else { return nil }
        pictures.setObject(image, forKey: poster.id as NSString)
        return image
    }

    // MARK: - Looking up

    /// Called with the whole list every second, so it only looks at what is new.
    func update(_ torrents: [Torrent]) {
        guard isOn, !Self.isPreview, restsUntil < .now else { return }
        for torrent in torrents where Self.maySend(torrent) {
            guard let guess = guess(torrent), !waiting.contains(guess.key), entries[guess.key]?.isOld ?? true,
                  guess.kind != .film || keyProblem == nil else { continue }
            waiting.insert(guess.key)
            queue.append(guess)
        }
        if !queue.isEmpty, !isWorking { isWorking = true; Task { await work() } }
    }

    func keyChanged() { keyProblem = nil }

    private func work() async {
        let session = ProxyConfiguration.session(for: \.forGeneral)
        var key: String?
        while isOn, !queue.isEmpty {
            let guess = queue.removeFirst()
            if guess.kind == .film, key == nil { key = Keychain.password(Self.keyItem) ?? "" }
            do {
                try await lookUp(guess, key: key ?? "", session: session)
            } catch let error as PosterError where error.isAboutKey {
                keyProblem = error
            } catch {
                // No internet, or too many questions. The rest can wait.
                restsUntil = .now + 300
                break
            }
            waiting.remove(guess.key)
            // TVmaze allows 20 questions in 10 seconds, and there is no hurry.
            try? await Task.sleep(for: .seconds(0.7))
        }
        queue = []
        waiting = []
        isWorking = false
    }

    private func lookUp(_ guess: TitleGuess, key: String, session: URLSession) async throws {
        let before = entries[guess.key]
        let results = try await PosterServices.search(guess.title, kind: guess.kind, year: guess.year, key: key, session: session)
        var found = PosterServices.match(guess, in: results)
        if let before, before.isChosen, let old = before.poster { found = results.first { $0.id == old.id } ?? found }
        if let poster = found, !(try await save(poster, session: session)) { found = nil }
        // The person may have chosen one in the meantime.
        guard entries[guess.key]?.date == before?.date else { return }
        entries[guess.key] = Entry(poster: found, isChosen: found != nil && before?.isChosen == true)
        saveIndex()
    }

    /// False when the service has no such picture, as Steam for some games.
    private func save(_ poster: Poster, session: URLSession) async throws -> Bool {
        let data: Data
        do { data = try await PosterServices.data(URLRequest(url: poster.picture), session: session) } catch PosterError.answer(404) { return false }
        let file = Self.file(poster)
        let isSaved = await Task.detached { Self.write(data, to: file) }.value
        pictures.removeObject(forKey: poster.id as NSString)
        return isSaved
    }

    /// Some originals are several megabytes; this is enough for the biggest place, on a Retina screen.
    private nonisolated static func write(_ data: Data, to file: URL) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                          kCGImageSourceThumbnailMaxPixelSize: 720] as CFDictionary),
              let target = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(target)
    }

    // MARK: - Choosing

    /// What the Choose Poster dialog shows. The person asked for it, with their own words.
    func search(_ title: String, kind: TitleGuess.Kind) async throws -> [Poster] {
        let key = kind == .film ? Keychain.password(Self.keyItem) ?? "" : ""
        return try await PosterServices.search(title, kind: kind, key: key, session: ProxyConfiguration.session(for: \.forGeneral))
    }

    func preview(_ poster: Poster) async -> NSImage? {
        if let known = picture(poster) { return known }
        return (try? await PosterServices.data(URLRequest(url: poster.picture), session: ProxyConfiguration.session(for: \.forGeneral))).flatMap { NSImage(data: $0) }
    }

    /// For this torrent and all with the same title. nil is no poster.
    func choose(_ poster: Poster?, for torrent: Torrent) async throws {
        if let poster, !(try await save(poster, session: ProxyConfiguration.session(for: \.forGeneral))) { throw PosterError.answer(404) }
        entries[key(torrent)] = Entry(poster: poster, isChosen: true)
        saveIndex()
    }

    // MARK: - Files

    private func saveIndex() { try? JSONEncoder().encode(entries).write(to: Self.index, options: .atomic) }

    func savedSize() -> Int64 {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.filter { $0.pathExtension == "jpg" }.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
    }

    func empty() {
        for file in (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? [] where file.pathExtension == "jpg" {
            try? FileManager.default.removeItem(at: file)
        }
        pictures.removeAllObjects()
        entries = [:]
        saveIndex()
    }
}

private extension PosterError {
    var isAboutKey: Bool { switch self { case .noKey, .wrongKey: true; case .answer: false } }
}
