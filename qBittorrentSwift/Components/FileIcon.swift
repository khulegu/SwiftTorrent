import SwiftUI

/// The icon of a file in a torrent, by its type. The same in every list of files.
struct FileIcon: View {
    let name: String
    var isDirectory = false

    var body: some View {
        let (symbol, tint) = look
        Image(systemName: symbol)
            .foregroundStyle(RowTint(color: tint))
            .frame(width: 16)
            .accessibilityHidden(true)
    }

    private var look: (symbol: String, tint: Color) {
        if isDirectory { return ("folder.fill", Color(hex: 0x6FA8DC)) }
        return switch (name as NSString).pathExtension.lowercased() {
        case "mkv", "mp4", "avi", "mov", "m4v": ("film.fill", Color(hex: 0x7E57C2))
        case "nfo", "txt", "md": ("doc.text", .secondary)
        case "jpg", "jpeg", "png", "gif", "webp": ("photo", Color(hex: 0x43A047))
        case "srt", "sub", "ass": ("captions.bubble", .secondary)
        default: ("doc", .secondary)
        }
    }
}
