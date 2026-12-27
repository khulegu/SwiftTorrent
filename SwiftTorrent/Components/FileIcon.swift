import SwiftUI
import UniformTypeIdentifiers

/// The icon of a file in a torrent: a tile with a colour and a symbol for its kind. The same in
/// every list of files.
struct FileIcon: View {
    let name: String
    var isDirectory = false
    /// For a group of files instead of one.
    var kind: FileKind?
    @Environment(\.backgroundProminence) private var backgroundProminence

    var body: some View {
        let kind = kind ?? (isDirectory ? .folder : FileKind(fileName: name))
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        Image(systemName: kind.symbol)
            .font(.system(size: 8.5, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: 16, height: 16)
            .background(kind.color, in: shape)
            // A line around it on the blue of a selected row, where some tiles would disappear.
            .overlay { if backgroundProminence == .increased { shape.strokeBorder(.white.opacity(0.7), lineWidth: 1) } }
            .accessibilityHidden(true)
    }
}

enum FileKind: CaseIterable {
    case folder, video, audio, image, subtitles, text, archive, disc, other

    init(fileName: String) {
        // An unfinished file is still what it is going to be.
        let name = fileName.lowercased().hasSuffix(".!qb") ? String(fileName.dropLast(4)) : fileName
        let type = (name as NSString).pathExtension.lowercased()
        self = Self.known[type] ?? Self.system(type)
    }

    /// The common ones in torrents, also those that macOS doesn't know or calls something else.
    private static let known: [String: FileKind] = {
        let lists: [(FileKind, String)] = [
            (.video, "mkv mp4 m4v avi mov wmv webm flv mpg mpeg ts m2ts vob ogv"),
            (.audio, "mp3 flac m4a m4b aac ogg opus wav aiff ape wma alac dsf"),
            (.image, "jpg jpeg png gif webp bmp tif tiff heic svg"),
            (.subtitles, "srt sub ass ssa vtt idx sup"),
            (.text, "txt nfo md pdf epub mobi azw3 doc docx rtf cue log sfv md5 sha1 sha256 html"),
            (.archive, "zip rar 7z tar gz bz2 xz zst tgz cbz cbr"),
            (.disc, "iso img dmg mdf nrg vhd vmdk"),
            // macOS takes it for an old kind of archive.
            (.other, "bin")
        ]
        return Dictionary(uniqueKeysWithValues: lists.flatMap { kind, types in types.split(separator: " ").map { (String($0), kind) } })
    }()

    private static func system(_ fileExtension: String) -> FileKind {
        // Parts of a RAR archive: r00, r01 and so on.
        if fileExtension.count == 3, fileExtension.first == "r", fileExtension.dropFirst().allSatisfy(\.isNumber) { return .archive }
        guard let type = UTType(filenameExtension: fileExtension) else { return .other }
        let kinds: [(UTType, FileKind)] = [(.movie, .video), (.audio, .audio), (.image, .image), (.diskImage, .disc), (.archive, .archive), (.text, .text)]
        return kinds.first { type.conforms(to: $0.0) }?.1 ?? .other
    }

    var symbol: String {
        switch self {
        case .folder: "folder.fill"
        case .video: "play.fill"
        case .audio: "music.note"
        case .image: "photo.fill"
        case .subtitles: "captions.bubble.fill"
        case .text: "text.alignleft"
        case .archive: "doc.zipper"
        case .disc: "opticaldisc.fill"
        case .other: "doc.fill"
        }
    }

    var color: Color {
        switch self {
        case .folder: Color(hex: 0x3E8EE0)
        case .video: Color(hex: 0x7E57C2)
        case .audio: Color(hex: 0xE0457B)
        case .image: Color(hex: 0x2F9E5A)
        case .subtitles: Color(hex: 0xD9822B)
        case .text: Color(hex: 0x7A808C)
        case .archive: Color(hex: 0xA5793F)
        case .disc: Color(hex: 0x0E93A8)
        case .other: Color(hex: 0x9AA0AB)
        }
    }
}

#Preview {
    let files = ["Movie.mkv", "Song.flac", "Poster.jpg", "Movie.en.srt", "Read me.nfo", "Extras.zip", "Extras.r01", "Disc.iso", "data.xyz", "Movie.mkv.!qB"]
    VStack(alignment: .leading, spacing: 6) {
        HStack { FileIcon(name: "Season 1", isDirectory: true); Text("Season 1") }
        ForEach(files, id: \.self) { name in HStack { FileIcon(name: name); Text(name) } }
        HStack { FileIcon(name: "Season 1", isDirectory: true); Text("Selected") }
            .padding(4).background(.blue).environment(\.backgroundProminence, .increased)
    }
    .padding()
}
