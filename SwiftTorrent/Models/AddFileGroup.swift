import Foundation

/// The files of a new torrent that belong together, such as all subtitles.
struct AddFileGroup: Identifiable {
    enum Kind: Int { case video, audio, disc, subtitles, image, text, archive, other }

    struct Item: Identifiable {
        let file: AddFile
        /// Before the name: the language of subtitles.
        var language: String?
        /// After it: the folder, when the files come from several.
        var folder: String?
        var id: AddFile.ID { file.id }
    }

    let kind: Kind
    let items: [Item]
    let size: Int64
    /// The language to keep with one click, when there are others too.
    let preferredLanguage: String?
    var id: Int { kind.rawValue }

    /// With so many files a filter helps.
    var isLong: Bool { items.count > 12 }

    func items(matching text: String) -> [Item] {
        text.isEmpty ? items : items.filter { $0.file.name.localizedCaseInsensitiveContains(text) || $0.language?.localizedCaseInsensitiveContains(text) == true }
    }

    var title: String {
        switch kind {
        case .video: "Videos"
        case .audio: "Music"
        case .disc: "Disc images"
        case .subtitles: "Subtitles"
        case .image: "Pictures"
        case .text: "Documents"
        case .archive: "Archives"
        case .other: "Other files"
        }
    }

    var icon: FileKind {
        switch kind {
        case .video: .video
        case .audio: .audio
        case .disc: .disc
        case .subtitles: .subtitles
        case .image: .image
        case .text: .text
        case .archive: .archive
        case .other: .other
        }
    }

    /// When every file is in another language, they are counted as languages.
    var word: String { kind == .subtitles && Set(items.compactMap(\.language)).count == items.count ? "language" : "file" }

    init(kind: Kind, files: [AddFile]) {
        self.kind = kind
        size = files.reduce(0) { $0 + $1.size }
        let folders = files.map { ((($0.path as NSString).deletingLastPathComponent) as NSString).lastPathComponent }
        let isSpread = Set(folders).count > 1
        let items = zip(files, folders).map { file, folder in
            Item(file: file, language: kind == .subtitles ? SubtitleLanguage.name(ofFile: file.name) : nil, folder: isSpread ? folder : nil)
        }
        let languages = Set(items.compactMap(\.language))
        preferredLanguage = languages.count > 1 ? SubtitleLanguage.preferred(among: languages) : nil
        self.items = items.sorted {
            if $0.language != $1.language, kind == .subtitles, !isSpread { return ($0.language ?? "").localizedStandardCompare($1.language ?? "") == .orderedAscending }
            return $0.file.path.localizedStandardCompare($1.file.path) == .orderedAscending
        }
    }

    /// Next to a film or an album the pictures and texts are extras, so they go together. Alone they are what the torrent is about.
    static func groups(of files: [AddFile]) -> [AddFileGroup] {
        var sorted: [Kind: [AddFile]] = [:]
        for file in files { sorted[Kind(FileKind(fileName: file.name)), default: []].append(file) }
        if sorted[.video] != nil || sorted[.audio] != nil || sorted[.disc] != nil {
            for kind in [Kind.image, .text, .archive] { if let extras = sorted.removeValue(forKey: kind) { sorted[.other, default: []] += extras } }
        }
        return sorted.map { AddFileGroup(kind: $0.key, files: $0.value) }.sorted { $0.kind.rawValue < $1.kind.rawValue }
    }
}

private extension AddFileGroup.Kind {
    init(_ kind: FileKind) {
        switch kind {
        case .video: self = .video
        case .audio: self = .audio
        case .disc: self = .disc
        case .subtitles: self = .subtitles
        case .image: self = .image
        case .text: self = .text
        case .archive: self = .archive
        case .folder, .other: self = .other
        }
    }
}
