import SwiftUI

/// Mirrors the states qBittorrent exposes over its API. Each case carries the label,
/// the glyph and the tint the UI uses in the table and the status sidebar.
enum TorrentState: String, CaseIterable, Identifiable {
    case downloadingMetadata  // magnet added, fetching the .torrent metadata
    case downloading
    case stalledDownloading
    case uploading            // seeding with active peers
    case stalledUploading
    case pausedDownload
    case pausedUpload
    case queuedDownload
    case queuedUpload
    case checking
    case moving
    case error
    case completed

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .downloadingMetadata: "Downloading metadata"
        case .downloading: "Downloading"
        case .stalledDownloading: "Stalled (DL)"
        // Also while nobody takes anything, as in qBittorrent. The filter Stalled Uploading finds those.
        case .uploading, .stalledUploading: "Seeding"
        case .pausedDownload: "Stopped"
        case .pausedUpload: "Completed"
        case .queuedDownload: "Queued (DL)"
        case .queuedUpload: "Queued (UP)"
        case .checking: "Checking"
        case .moving: "Moving"
        case .error: "Errored"
        case .completed: "Completed"
        }
    }

    /// For the bar of the Minimal table. A full bar already says that a queued torrent is one that uploads.
    var shortName: String {
        switch self {
        case .downloadingMetadata: "Metadata"
        case .stalledDownloading: "Stalled"
        case .queuedDownload, .queuedUpload: "Queued"
        default: displayName
        }
    }

    var symbol: String {
        switch self {
        case .downloadingMetadata: "ellipsis.circle.fill"
        case .downloading, .stalledDownloading, .queuedDownload: "arrow.down.circle.fill"
        case .uploading, .stalledUploading, .queuedUpload: "arrow.up.circle.fill"
        case .pausedDownload: "stop.fill"
        case .pausedUpload, .completed: "checkmark.circle.fill"
        case .checking: "arrow.triangle.2.circlepath"
        case .moving: "scope"
        case .error: "exclamationmark.circle.fill"
        }
    }

    /// Green downloads, blue seeds or is done, orange is stuck, red needs you, purple is a short job. The rest is grey.
    var tint: Color {
        switch self {
        case .downloading: QB.downloading
        case .uploading, .pausedUpload, .completed: QB.seeding
        case .stalledDownloading: QB.stalled
        case .error: QB.error
        case .downloadingMetadata, .checking, .moving: QB.busy
        case .stalledUploading, .queuedDownload, .queuedUpload, .pausedDownload: QB.resting
        }
    }

    /// The progress bar's fill: blue as in qBittorrent, also when it is done. Grey while stopped, red after an error.
    var progressTint: Color {
        switch self {
        case .pausedDownload, .queuedDownload: QB.restingBar
        case .error: QB.errorBar
        default: .accentColor
        }
    }

    var isPaused: Bool { self == .pausedDownload || self == .pausedUpload }
    var isDownloading: Bool { self == .downloading || self == .stalledDownloading || self == .queuedDownload || self == .downloadingMetadata }
    var isSeeding: Bool { self == .uploading || self == .stalledUploading || self == .queuedUpload }
    var isStalled: Bool { self == .stalledDownloading || self == .stalledUploading }
}
