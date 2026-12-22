import SwiftUI

struct TrackerInfo: Identifiable {
    let id = UUID()
    var tier: String          // "" for DHT/PeX/LSD pseudo-entries
    var url: String
    var status: Status
    var peers: Int
    var seeds: Int
    var leeches: Int
    var downloaded: Int
    var message: String

    enum Status: String {
        case working = "Working"
        case notWorking = "Not working"
        case updating = "Updating…"
        case disabled = "Disabled"

        var tint: Color {
            switch self {
            case .working: QB.downloading
            case .notWorking: QB.error
            case .updating: .secondary
            case .disabled: .secondary
            }
        }
    }
}
