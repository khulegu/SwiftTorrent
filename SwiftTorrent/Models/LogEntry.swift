import SwiftUI

/// One line of the execution log.
struct LogEntry: Identifiable {
    enum Level: Int, CaseIterable, Identifiable {
        case normal, info, warning, critical
        var id: Int { rawValue }
        var label: String {
            switch self {
            case .normal: "Normal"
            case .info: "Information"
            case .warning: "Warning"
            case .critical: "Critical"
            }
        }
        var tint: Color {
            switch self {
            case .normal: .primary
            case .info: QB.seeding
            case .warning: QB.lock
            case .critical: QB.error
            }
        }
        var symbol: String {
            switch self {
            case .normal: "circle"
            case .info: "info.circle"
            case .warning: "exclamationmark.triangle"
            case .critical: "xmark.octagon"
            }
        }
    }

    let id: Int
    let date: Date
    let level: Level
    let message: String
}
