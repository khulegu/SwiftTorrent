import SwiftUI

enum FilePriority: String, CaseIterable, Identifiable {
    case skip = "Do not download"
    case normal = "Normal"
    case high = "High"
    case maximal = "Maximal"

    var id: String { rawValue }
}

/// A node in a torrent's content tree. Directories carry `children`; files leave it nil.
struct TorrentFile: Identifiable {
    var id = UUID()
    var name: String
    var size: Int64
    var progress: Double
    var priority: FilePriority
    var isDirectory: Bool
    var children: [TorrentFile]?

    /// Path within the torrent (e.g. "Show/Sub/file.mkv"); joined with the save path to
    /// locate the file on disk and used as the base for renames.
    var relativePath: String = ""

    /// Tri-state-ish selection used by the checkboxes in the Content tab.
    var isSelected: Bool

    /// Swarm availability for this file's pieces (peers + our own copy).
    var availability: Double = 0

    var remaining: Int64 { max(0, Int64(Double(size) * (1 - min(max(progress, 0), 1)))) }

    var symbol: String {
        if isDirectory { return "folder.fill" }
        switch (name as NSString).pathExtension.lowercased() {
        case "mkv", "mp4", "avi", "mov", "m4v": return "film.fill"
        case "nfo", "txt", "md": return "doc.text"
        case "jpg", "jpeg", "png", "gif", "webp": return "photo"
        case "srt", "sub", "ass": return "captions.bubble"
        default: return "doc"
        }
    }

    var iconTint: Color {
        if isDirectory { return Color(hex: 0x6FA8DC) }
        switch (name as NSString).pathExtension.lowercased() {
        case "mkv", "mp4", "avi", "mov", "m4v": return Color(hex: 0x7E57C2)
        case "jpg", "jpeg", "png", "gif", "webp": return Color(hex: 0x43A047)
        default: return .secondary
        }
    }
}
