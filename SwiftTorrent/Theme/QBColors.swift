import SwiftUI

extension Color {
    init(hex: UInt32) {
        let r = Double((hex >> 16) & 0xFF) / 255
        let g = Double((hex >> 8) & 0xFF) / 255
        let b = Double(hex & 0xFF) / 255
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }

    /// The dark one is lighter, because small text and icons need it on a dark window.
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            NSColor(Color(hex: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light))
        })
    }
}

/// One colour, one meaning. They are the system's colours; on a light window they are darker than the
/// system's own, which can't be read there as small text.
enum QB {
    static let downloading = Color(light: 0x1F8A3B, dark: 0x30D158)   // green
    static let seeding = Color(light: 0x0A6FDC, dark: 0x409CFF)       // blue
    static let stalled = Color(light: 0xB86200, dark: 0xFF9F0A)       // orange: a download that is stuck
    static let error = Color(light: 0xD0312B, dark: 0xFF6961)         // red
    static let errorBar = Color(hex: 0xD0312B)                        // with white text on it
    static let busy = Color(light: 0x8944AB, dark: 0xBF7AF2)          // purple: a job that is over soon
    static let resting = Color(light: 0x73737B, dark: 0x96969E)       // grey
    static let restingBar = Color(hex: 0x73737B)

    static let lock = Color(hex: 0xF0A030)           // toolbar lock / alt-speed
}

/// A qBittorrent colour for text or an icon in a table row. On the blue background of a
/// selected row it gives way to the system's white, as Finder's tags and icons do.
struct RowTint: ShapeStyle {
    var color: Color

    func resolve(in environment: EnvironmentValues) -> some ShapeStyle {
        environment.backgroundProminence == .increased ? AnyShapeStyle(.primary) : AnyShapeStyle(color)
    }
}

extension ShapeStyle where Self == RowTint {
    /// Grey, and white in a selected row.
    static var quiet: RowTint { RowTint(color: .secondary) }
}
