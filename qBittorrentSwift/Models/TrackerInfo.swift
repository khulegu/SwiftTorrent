import SwiftUI

struct TrackerInfo: Identifiable {
    var tier: String          // "" for the DHT/PeX/LSD rows
    var url: String
    var status: Status
    var seeds: Int?           // nil when the tracker doesn't say
    var leeches: Int?
    var downloaded: Int?
    var message: String

    /// Stable across polls, so a selected row stays selected.
    var id: String { url }

    /// DHT, PeX and local discovery are listed next to the trackers but can't be edited.
    var isPeerSource: Bool { url.hasPrefix("** [") }

    enum Status: String {
        case working = "Working"
        case notWorking = "Not working"
        case notContacted = "Not contacted yet"
        case updating = "Updating…"
        case disabled = "Disabled"

        var tint: Color {
            switch self {
            case .working: QB.downloading
            case .notWorking: QB.error
            case .updating, .notContacted, .disabled: .secondary
            }
        }
    }
}
