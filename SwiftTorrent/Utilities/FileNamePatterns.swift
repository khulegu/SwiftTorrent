import Foundation

/// File names with * and ?, one per entry, as in qBittorrent's "excluded file names". A name
/// without a wildcard has to match exactly; case never matters.
struct FileNamePatterns {
    private let predicates: [NSPredicate]

    init(_ patterns: [String]) {
        predicates = patterns.map { NSPredicate(format: "SELF LIKE[c] %@", $0) }
    }

    var isEmpty: Bool { predicates.isEmpty }

    /// Any part of the path may match, so a folder's name excludes everything in it.
    func matches(_ path: String) -> Bool {
        let parts = path.split(separator: "/").map(String.init)
        return predicates.contains { predicate in parts.contains { predicate.evaluate(with: $0) } }
    }
}
