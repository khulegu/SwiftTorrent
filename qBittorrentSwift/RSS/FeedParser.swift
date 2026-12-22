import Foundation

struct RSSArticle: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var date: Date
    var author = ""
    var description = ""
    /// The page about it.
    var link = ""
    /// What downloads it: a magnet link or the address of a torrent file.
    var torrentURL = ""
    var isRead = false
}

struct ParsedFeed {
    var title = ""
    var articles: [RSSArticle] = []
}

/// Reads RSS 0.9x, 1.0, 2.0 and Atom.
final class FeedParser: NSObject, XMLParserDelegate {
    private var feed = ParsedFeed()
    private var article: RSSArticle?
    private var path: [String] = []
    private var text = ""
    private var hasDate = false

    static func parse(_ data: Data) throws -> ParsedFeed {
        let delegate = FeedParser()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        // Feeds are often cut off or slightly broken; what was read until then is still good.
        if !parser.parse(), delegate.feed.articles.isEmpty { throw parser.parserError ?? CocoaError(.coderInvalidValue) }
        return delegate.feed
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        path.append(name)
        text = ""
        if name == "item" || name == "entry" {
            article = RSSArticle(id: "", title: "", date: .now)
            hasDate = false
        }
        guard article != nil else { return }
        switch name {
        case "enclosure":
            let url = attributes["url"] ?? ""
            if attributes["type"] == "application/x-bittorrent" || article?.torrentURL.isEmpty == true { article?.torrentURL = url }
        case "link":
            guard let href = attributes["href"] else { break }   // Atom
            if attributes["type"] == "application/x-bittorrent" || href.lowercased().hasPrefix("magnet:") { article?.torrentURL = href }
            else if attributes["rel"] ?? "alternate" == "alternate" { article?.link = href }
            else if attributes["rel"] == "enclosure", article?.torrentURL.isEmpty == true { article?.torrentURL = href }
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
    func parser(_ parser: XMLParser, foundCDATA block: Data) { text += String(decoding: block, as: UTF8.self) }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        path.removeLast()
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        text = ""
        guard article != nil else {
            if name == "title", feed.title.isEmpty { feed.title = value }
            return
        }
        switch name {
        case "item", "entry":
            if var done = article {
                if done.torrentURL.isEmpty { done.torrentURL = done.link }
                if done.link.isEmpty, !done.torrentURL.lowercased().hasPrefix("magnet:") { done.link = done.torrentURL }
                if done.id.isEmpty { done.id = done.torrentURL.isEmpty ? done.title : done.torrentURL }
                if !done.id.isEmpty { feed.articles.append(done) }
            }
            article = nil
        case "title" where path.last == "item" || path.last == "entry": article?.title = value
        case "link" where !value.isEmpty:
            if value.lowercased().hasPrefix("magnet:") { article?.torrentURL = value } else { article?.link = value }
        case "guid", "id": article?.id = value
        case "pubDate", "dc:date", "published": if let date = Self.date(value) { article?.date = date; hasDate = true }
        case "updated": if !hasDate, let date = Self.date(value) { article?.date = date }
        case "description", "content:encoded", "summary", "content":
            if value.count > (article?.description.count ?? 0) { article?.description = value }
        case "author", "dc:creator", "name": if !value.isEmpty { article?.author = value }
        case "magnetURI", "torrent:magnetURI": if !value.isEmpty { article?.torrentURL = value }
        default: break
        }
    }

    private static let formatters: [DateFormatter] = ["EEE, d MMM yyyy HH:mm:ss Z", "EEE, d MMM yyyy HH:mm Z", "d MMM yyyy HH:mm:ss Z",
                                                      "EEE, d MMM yyyy HH:mm:ss zzz", "yyyy-MM-dd HH:mm:ss"].map {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = $0
        return formatter
    }

    static func date(_ text: String) -> Date? {
        for formatter in formatters { if let date = formatter.date(from: text) { return date } }
        return (try? Date(text, strategy: .iso8601)) ?? (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
    }
}
