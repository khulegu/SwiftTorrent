import SwiftUI

extension Color {
    init(hex: UInt32) {
        let r = Double((hex >> 16) & 0xFF) / 255
        let g = Double((hex >> 8) & 0xFF) / 255
        let b = Double(hex & 0xFF) / 255
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }
}

/// Palette pulled from the qBittorrent desktop client so the clone reads the same at a glance.
enum QB {
    static let downloading = Color(hex: 0x2E8B2E)   // green torrent name + down arrows
    static let seeding = Color(hex: 0x1E72D6)        // blue up arrows
    static let completed = Color(hex: 0x7E57C2)      // violet check
    static let stopped = Color(hex: 0x7A7A7A)        // grey square
    static let stalled = Color(hex: 0x4FA3E3)        // light blue
    static let checking = Color(hex: 0x1E72D6)
    static let moving = Color(hex: 0x00ACC1)         // cyan
    static let error = Color(hex: 0xD64541)          // red
    static let inactive = Color(hex: 0xD64541)
    static let active = Color(hex: 0x2E8B2E)

    static let progress = Color(hex: 0x3478F6)       // progress bar fill
    static let lock = Color(hex: 0xF0A030)           // toolbar lock / alt-speed
    static let addBlue = Color(hex: 0x2D8CF0)
}

/// A qBittorrent colour for text or an icon in a table row. On the blue background of a
/// selected row it gives way to the system's white, as Finder's tags and icons do.
struct RowTint: ShapeStyle {
    var color: Color

    func resolve(in environment: EnvironmentValues) -> some ShapeStyle {
        environment.backgroundProminence == .increased ? AnyShapeStyle(.primary) : AnyShapeStyle(color)
    }
}
