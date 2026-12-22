import SwiftUI

/// The STATUS section of the sidebar. Each case knows how to label itself and how to
/// decide whether a torrent belongs to it, so counts and filtering share one definition.
enum StatusFilter: String, CaseIterable, Identifiable {
    case all, downloading, seeding, completed, running, stopped
    case active, inactive, stalled, stalledUploading, stalledDownloading
    case checking, moving, errored

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: "All"
        case .downloading: "Downloading"
        case .seeding: "Seeding"
        case .completed: "Completed"
        case .running: "Running"
        case .stopped: "Stopped"
        case .active: "Active"
        case .inactive: "Inactive"
        case .stalled: "Stalled"
        case .stalledUploading: "Stalled Uploading"
        case .stalledDownloading: "Stalled Downloading"
        case .checking: "Checking"
        case .moving: "Moving"
        case .errored: "Errored"
        }
    }

    var symbol: String {
        switch self {
        case .all: "shuffle"
        case .downloading: "arrow.down"
        case .seeding: "arrow.up"
        case .completed: "checkmark"
        case .running: "play.fill"
        case .stopped: "stop.fill"
        case .active: "arrow.up.arrow.down"
        case .inactive: "arrow.up.arrow.down"
        case .stalled: "arrow.up.arrow.down"
        case .stalledUploading: "arrow.up"
        case .stalledDownloading: "arrow.down"
        case .checking: "arrow.triangle.2.circlepath"
        case .moving: "scope"
        case .errored: "exclamationmark.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .all: Color(hex: 0xC2569B)
        case .downloading, .stalledDownloading: QB.downloading
        case .seeding, .stalledUploading, .checking: QB.seeding
        case .completed: QB.completed
        case .running, .active: QB.downloading
        case .stopped: QB.stopped
        case .inactive: QB.error
        case .stalled: QB.stalled
        case .moving: QB.moving
        case .errored: QB.error
        }
    }

    func matches(_ t: Torrent) -> Bool {
        switch self {
        case .all: true
        case .downloading: t.state.isDownloading
        case .seeding: t.state.isSeeding
        case .completed: t.progress >= 1.0
        case .running: !t.state.isPaused
        case .stopped: t.state.isPaused
        case .active: t.isActive
        case .inactive: !t.isActive
        case .stalled: t.state.isStalled
        case .stalledUploading: t.state == .stalledUploading
        case .stalledDownloading: t.state == .stalledDownloading
        case .checking: t.state == .checking
        case .moving: t.state == .moving
        case .errored: t.state == .error
        }
    }
}

enum DetailTab: String, CaseIterable, Identifiable {
    case general = "General"
    case trackers = "Trackers"
    case peers = "Peers"
    case httpSources = "HTTP Sources"
    case content = "Content"
    case speed = "Speed"

    var id: String { rawValue }
}
