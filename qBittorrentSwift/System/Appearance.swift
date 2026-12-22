import SwiftUI

/// Light, dark, or as the Mac is set. It goes for every window of the app, alerts too.
enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark

    static let key = "appearance"
    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    @MainActor
    func apply() {
        NSApp.appearance = switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    @MainActor
    static func applyStored() {
        (UserDefaults.standard.string(forKey: key).flatMap(Appearance.init) ?? .system).apply()
    }
}
