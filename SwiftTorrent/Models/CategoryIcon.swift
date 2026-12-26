import SwiftUI

/// The icons a category can have. `dot` is a category without one.
enum CategoryIcon: String, CaseIterable, Identifiable {
    case dot, film, tv, anime, theater, music, headphones, microphone
    case book, magazine, course, document, photo, game, app, code
    case disc, archive, sport, kids, food, work, heart, star

    var id: Self { self }

    var symbol: String {
        switch self {
        case .dot: "circle.fill"
        case .film: "film.fill"
        case .tv: "tv.fill"
        case .anime: "sparkles"
        case .theater: "theatermasks.fill"
        case .music: "music.note"
        case .headphones: "headphones"
        case .microphone: "mic.fill"
        case .book: "book.fill"
        case .magazine: "magazine.fill"
        case .course: "graduationcap.fill"
        case .document: "doc.text.fill"
        case .photo: "photo.fill"
        case .game: "gamecontroller.fill"
        case .app: "square.grid.2x2.fill"
        case .code: "terminal.fill"
        case .disc: "opticaldisc.fill"
        case .archive: "archivebox.fill"
        case .sport: "sportscourt.fill"
        case .kids: "teddybear.fill"
        case .food: "fork.knife"
        case .work: "briefcase.fill"
        case .heart: "heart.fill"
        case .star: "star.fill"
        }
    }

    var label: String {
        switch self {
        case .dot: "Dot"
        case .film: "Film"
        case .tv: "TV"
        case .anime: "Anime"
        case .theater: "Theater"
        case .music: "Music"
        case .headphones: "Headphones"
        case .microphone: "Microphone"
        case .book: "Book"
        case .magazine: "Magazine"
        case .course: "Course"
        case .document: "Document"
        case .photo: "Photo"
        case .game: "Game"
        case .app: "App"
        case .code: "Code"
        case .disc: "Disc"
        case .archive: "Archive"
        case .sport: "Sport"
        case .kids: "Kids"
        case .food: "Food"
        case .work: "Work"
        case .heart: "Heart"
        case .star: "Star"
        }
    }

    /// Words in a category's name that ask for this icon. Their plural counts too.
    private var words: String {
        switch self {
        case .dot: ""
        case .film: "movie film cinema"
        case .tv: "tv show series episode season"
        case .anime: "anime cartoon"
        case .theater: "theater theatre comedy"
        case .music: "music song album flac mp3 soundtrack"
        case .headphones: "audiobook audio"
        case .microphone: "podcast radio"
        case .book: "book ebook comic manga novel"
        case .magazine: "magazine newspaper"
        case .course: "course tutorial school study education lesson"
        case .document: "document doc pdf paper"
        case .photo: "photo picture image wallpaper"
        case .game: "game gaming rom"
        case .app: "app software program application"
        case .code: "code linux programming development"
        case .disc: "iso disc dvd cd"
        case .archive: "archive backup other misc"
        case .sport: "sport football basketball"
        case .kids: "kid child children family"
        case .food: "food cooking recipe"
        case .work: "work office job"
        case .heart: "favorite favourite"
        case .star: "best new"
        }
    }

    /// A stable Finder-tag-style color per category name.
    static func color(of name: String) -> Color {
        let palette: [Color] = [.red, .orange, .yellow, .green, .blue, .purple, .pink, .teal]
        var hash = 5381
        for byte in name.utf8 { hash = (hash &* 33) ^ Int(byte) }
        return palette[abs(hash) % palette.count]
    }

    private static let byWord: [String: CategoryIcon] = Dictionary(
        allCases.flatMap { icon in icon.words.split(separator: " ").map { (String($0), icon) } }, uniquingKeysWith: { first, _ in first })

    /// The one that fits the name, "TV Shows" for example. In "Movies/Kids" the last part counts first.
    static func fitting(_ name: String) -> CategoryIcon {
        for part in name.lowercased().split(separator: "/").reversed() {
            for word in part.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
                let word = String(word)
                if let icon = byWord[word] ?? (word.hasSuffix("s") ? byWord[String(word.dropLast())] : nil) { return icon }
            }
        }
        return .dot
    }
}

/// The icons people chose, by the name of the category. A server doesn't know about them, so a
/// category with the same name has the same icon everywhere.
@MainActor @Observable
final class CategoryIcons {
    static let shared = CategoryIcons()
    private static let key = "categoryIcons"

    private var chosen = UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:] {
        didSet { UserDefaults.standard.set(chosen, forKey: Self.key) }
    }

    /// The chosen one, or the one that fits the name.
    subscript(_ name: String) -> CategoryIcon { chosen[name].flatMap(CategoryIcon.init) ?? .fitting(name) }

    func choose(_ icon: CategoryIcon, for name: String) { chosen[name] = icon.rawValue }
    func forget(_ name: String) { if chosen[name] != nil { chosen[name] = nil } }
}
