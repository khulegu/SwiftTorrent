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

/// One colour, one meaning. All are about equally strong, and can be read as small text on a light and
/// on a dark window (WCAG 4.5 or more). Only the red is a step stronger.
enum QB {
    static let downloading = Color(light: 0x008236, dark: 0x45CC6A)   // green
    static let seeding = Color(light: 0x1369CB, dark: 0x70ADFE)       // blue
    static let stalled = Color(light: 0xA05602, dark: 0xFB9A32)       // orange: a download that is stuck
    static let error = Color(light: 0xC51D24, dark: 0xFE5C59)         // red
    static let errorBar = Color(hex: 0xC51D24)                        // with white text on it
    static let busy = Color(light: 0x8946BA, dark: 0xC58FF3)          // purple: a job that is over soon
    static let resting = Color(light: 0x6A6B73, dark: 0x9698A0)       // grey
    static let restingBar = Color(hex: 0x6A6B73)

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
