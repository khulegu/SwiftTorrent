import Foundation

/// A poster that a service has, and where it comes from.
struct Poster: Codable, Hashable, Identifiable {
    var source: PosterSource
    var number: Int
    var kind: TitleGuess.Kind
    var title: String
    var year: Int?
    var picture: URL
    /// The page about it, for the credit.
    var page: URL

    var id: String { "\(source.rawValue)-\(number)" }
}

enum PosterSource: String, Codable {
    case tmdb, tvmaze, steam
    var label: String { switch self { case .tmdb: "TMDB"; case .tvmaze: "TVmaze"; case .steam: "Steam" } }

    init(for kind: TitleGuess.Kind) {
        switch kind { case .film: self = .tmdb; case .tv: self = .tvmaze; case .game: self = .steam }
    }
}

enum PosterError: LocalizedError {
    case noKey, wrongKey, answer(Int)

    var errorDescription: String? {
        switch self {
        case .noKey: "Films need a key from TMDB. You can add it in Settings > Interface."
        case .wrongKey: "TMDB doesn\u{2019}t know this key. Check it in Settings > Interface."
        case .answer(let code): "The service answered with error \(code). Try again later."
        }
    }
}

/// Asks TMDB for films, TVmaze for TV shows and Steam for games. They get a title and maybe a year,
/// and nothing else about the torrent.
enum PosterServices {
    static func search(_ title: String, kind: TitleGuess.Kind, year: Int? = nil, key: String, session: URLSession) async throws -> [Poster] {
        switch kind {
        case .film: try await films(title, year: year, key: key, session: session)
        case .tv: try await shows(title, session: session)
        case .game: try await games(title, session: session)
        }
    }

    /// The result that is surely meant, or nil: no poster is better than a wrong one.
    static func match(_ guess: TitleGuess, in results: [Poster]) -> Poster? {
        let wanted = TitleGuess.plain(guess.title)
        let same = results.filter { TitleGuess.plain($0.title) == wanted }
        guard let year = guess.year, guess.kind != .game else { return same.count == 1 ? same[0] : nil }
        if let exact = same.first(where: { $0.year == year }) { return exact }
        let near = same.filter { $0.year.map { abs($0 - year) <= 1 } == true }
        return near.count == 1 ? near[0] : nil
    }

    static func data(_ request: URLRequest, session: URLSession) async throws -> Data {
        var request = request
        request.timeoutInterval = 20
        let (data, response) = try await session.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw PosterError.answer(code) }
        return data
    }

    private static func request(_ address: String, _ query: [String: String]) -> URLRequest {
        var parts = URLComponents(string: address)!
        parts.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        // A plus is a space for some servers.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return URLRequest(url: parts.url!)
    }

    private static func year(_ date: String?) -> Int? { date.flatMap { Int($0.prefix(4)) } }

    // MARK: TMDB

    private struct Films: Decodable {
        struct Film: Decodable { var id: Int; var title: String; var release_date: String?; var poster_path: String? }
        var results: [Film]
    }

    private static func films(_ title: String, year: Int?, key: String, session: URLSession) async throws -> [Poster] {
        guard !key.isEmpty else { throw PosterError.noKey }
        var query = ["query": title, "include_adult": "false"]
        if let year { query["year"] = String(year) }
        // TMDB gives everyone two: a short key, and a long token that goes in the header.
        let isToken = key.count > 40
        if !isToken { query["api_key"] = key }
        var request = request("https://api.themoviedb.org/3/search/movie", query)
        if isToken { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        do {
            return try JSONDecoder().decode(Films.self, from: await data(request, session: session)).results.compactMap { film in
                guard let path = film.poster_path, let picture = URL(string: "https://image.tmdb.org/t/p/w500\(path)") else { return nil }
                return Poster(source: .tmdb, number: film.id, kind: .film, title: film.title, year: Self.year(film.release_date), picture: picture,
                              page: URL(string: "https://www.themoviedb.org/movie/\(film.id)")!)
            }
        } catch PosterError.answer(401) { throw PosterError.wrongKey }
    }

    // MARK: TVmaze

    private struct ShowResult: Decodable {
        struct Show: Decodable { var id: Int; var name: String; var premiered: String?; var url: URL; var image: Picture? }
        struct Picture: Decodable { var medium: URL?; var original: URL? }
        var show: Show
    }

    private static func shows(_ title: String, session: URLSession) async throws -> [Poster] {
        try JSONDecoder().decode([ShowResult].self, from: await data(request("https://api.tvmaze.com/search/shows", ["q": title]), session: session)).compactMap { result in
            let show = result.show
            guard let picture = show.image?.original ?? show.image?.medium else { return nil }
            return Poster(source: .tvmaze, number: show.id, kind: .tv, title: show.name, year: year(show.premiered), picture: picture, page: show.url)
        }
    }

    // MARK: Steam

    private struct Games: Decodable {
        struct Game: Decodable { var id: Int; var name: String; var type: String }
        var items: [Game]
    }

    private static func games(_ title: String, session: URLSession) async throws -> [Poster] {
        let query = ["term": title, "l": "english", "cc": "US"]
        return try JSONDecoder().decode(Games.self, from: await data(request("https://store.steampowered.com/api/storesearch/", query), session: session)).items.compactMap { game in
            guard game.type == "app" else { return nil }
            return Poster(source: .steam, number: game.id, kind: .game, title: game.name,
                          picture: URL(string: "https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/\(game.id)/library_600x900.jpg")!,
                          page: URL(string: "https://store.steampowered.com/app/\(game.id)")!)
        }
    }
}
