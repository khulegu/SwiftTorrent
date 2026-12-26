import Foundation

/// What a torrent's name says about the film, TV show or game in it. Nil when it doesn't look like
/// one, and then nothing is sent to anyone.
struct TitleGuess: Hashable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case film, tv, game
        var id: Self { self }
        var label: String { switch self { case .film: "Film"; case .tv: "TV show"; case .game: "Game" } }
    }

    var kind: Kind
    var title: String
    var year: Int?
    var season: Int?

    /// All torrents with the same key share a poster: ten episodes are one question.
    var key: String { "\(kind.rawValue)|\(Self.plain(title))|\(year ?? 0)" }

    /// - Parameter category: the icon of the torrent's category, which often says what it is.
    init?(name: String, category: CategoryIcon = .dot) {
        let wanted: Kind?
        switch category {
        case .film: wanted = .film
        case .tv, .anime: wanted = .tv
        case .game: wanted = .game
        case .music, .headphones, .microphone, .book, .magazine, .course, .document, .photo, .app, .code, .work: return nil
        default: wanted = nil
        }

        var raw = name
        if [.video, .archive, .disc].contains(FileKind(fileName: name)) { raw = (name as NSString).deletingPathExtension }
        raw = raw.replacing(/\[[^\]]*\]|\{[^}]*\}/, with: " ")

        if wanted == .game || (wanted == nil && Self.isGame(name)) {
            let end = raw.firstMatch(of: Self.gameEnd)?.range.lowerBound ?? raw.endIndex
            guard let title = Self.clean(String(raw[..<end])) else { return nil }
            self.init(kind: .game, title: title)
            return
        }

        let text = Self.spaced(raw)
        // Also in a category for films: people put shows there too.
        if let match = text.firstMatch(of: Self.season), let title = Self.clean(String(match.1)) {
            let season = [match.2, match.3, match.4].compactMap { $0 }.first.flatMap { Int($0) }
            // "Shogun 2024 S01"
            if let dated = title.wholeMatch(of: /(.+?)\s*\(?((?:19|20)\d\d)\)?/), let short = Self.clean(String(dated.1)) {
                self.init(kind: .tv, title: short, year: Int(dated.2), season: season)
            } else {
                self.init(kind: .tv, title: title, season: season)
            }
            return
        }

        // The last year in the name, because a title can have one too: "2012 2009 1080p".
        let thisYear = Calendar(identifier: .gregorian).component(.year, from: .now)
        let year = text.matches(of: /\b(?:19|20)\d\d\b/).last { match in
            Int(match.0).map { $0 <= thisYear + 1 } == true && Self.clean(String(text[..<match.range.lowerBound])) != nil
        }
        let rest = year.map { text[$0.range.upperBound...] } ?? text[...]
        let marker = rest.firstMatch(of: Self.video)
        // Without a category, only what looks like a video file. "Ubuntu 2024" is not a film.
        let isDatedVideo = year != nil && FileKind(fileName: name) == .video
        guard wanted != nil || marker != nil || isDatedVideo else { return nil }
        let end = year?.range.lowerBound ?? marker?.range.lowerBound ?? text.endIndex
        guard var title = Self.clean(String(text[..<end])) else { return nil }
        // "Show - 05", as anime is often named.
        if wanted == .tv { title = title.replacing(/\s-\s\d{1,3}(?:v\d)?$/, with: "") }
        self.init(kind: wanted ?? .film, title: title, year: year.flatMap { Int($0.0) })
    }

    init(kind: Kind, title: String, year: Int? = nil, season: Int? = nil) {
        self.kind = kind
        self.title = title
        self.year = year
        self.season = season
    }

    /// For comparing titles: "WALL·E" and "Wall-E" are the same.
    static func plain(_ title: String) -> String {
        let folded = title.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).replacingOccurrences(of: "&", with: "and")
        let words = folded.split { !$0.isLetter && !$0.isNumber }
        return (words.count > 1 && words.first == "the" ? words.dropFirst() : words[...]).joined()
    }

    /// The name without dots, to start a search with.
    static func spaced(_ name: String) -> String {
        name.replacing(/[._]/, with: " ").replacing(/\s+/, with: " ").trimmingCharacters(in: .whitespaces)
    }

    private static func clean(_ text: String) -> String? {
        let title = spaced(text).trimmingCharacters(in: CharacterSet(charactersIn: " -–([:,+"))
        return title.contains { $0.isLetter || $0.isNumber } ? title : nil
    }

    private static func isGame(_ name: String) -> Bool {
        spaced(name).contains(/\b(?:repack|gog|nsw|ps[345]|xbox)\b/.ignoresCase()) && !spaced(name).contains(video)
    }

    private static let season = /^(.+?)[\s\-(]+(?:s(\d{1,2})(?:[\s\-]*e\d{1,3}.*)?|(\d{1,2})x\d{2,3}|seasons?\s+(\d{1,2})|complete\s+series)\b/.ignoresCase()
    private static let video = /\b(?:2160p|1080[pi]|720p|576p|480p|4k|uhd|blu-?ray|b[dr]-?rip|web|web-?(?:dl|rip)|hdtv|hdrip|dvd(?:rip|scr|r)|remux|x26[45]|h\s?26[45]|hevc|av1|xvid|divx|hdr(?:10)?)\b/.ignoresCase()
    /// A version, the kind of computer, or anything in brackets ends a game's title.
    private static let gameEnd = /[\s._\-]+(?:v?\d+(?:\.\d+)+|v\d+|(?:repack|gog|multi\d*|mac(?:os)?|osx|win(?:dows|64)?|linux|x64|x86|build|update|nsw|ps[345]|xbox|deluxe|goty)\b)|\s*\(/.ignoresCase()
}
