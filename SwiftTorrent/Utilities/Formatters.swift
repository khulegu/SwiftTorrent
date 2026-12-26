import Foundation

/// qBittorrent reports sizes in binary units (KiB/MiB/GiB) rather than the decimal
/// units `ByteCountFormatter` produces, so the formatting is done by hand to match.
enum Format {
    private static let units = ["B", "KiB", "MiB", "GiB", "TiB", "PiB"]

    static func size(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "0 B" }
        var value = Double(bytes)
        var unit = 0
        while value >= 1024 && unit < units.count - 1 {
            value /= 1024
            unit += 1
        }
        let decimals = unit == 0 ? 0 : 1
        return "\(trim(value, decimals: decimals)) \(units[unit])"
    }

    static func speed(_ bytesPerSecond: Int64) -> String {
        guard bytesPerSecond > 0 else { return "0 B/s" }
        return "\(size(bytesPerSecond))/s"
    }

    /// "2.4M", "312K": at most four characters, for the Dock icon and the menu bar.
    static func shortSpeed(_ bytesPerSecond: Int64) -> String {
        guard bytesPerSecond > 0 else { return "0K" }
        var value = max(Double(bytesPerSecond) / 1024, 1), units = ["K", "M", "G"][...]
        while value >= 999.5, units.count > 1 { value /= 1024; units.removeFirst() }
        let hasDecimal = units.first != "K" && value < 9.95
        return String(format: hasDecimal ? "%.1f" : "%.0f", value) + units.first!
    }

    static func percent(_ fraction: Double) -> String {
        String(format: "%.1f%%", min(max(fraction, 0), 1) * 100)
    }

    static func ratio(_ value: Double) -> String {
        value < 0 ? "∞" : String(format: "%.2f", value)
    }

    static func eta(_ seconds: Int?) -> String {
        guard let seconds, seconds >= 0 else { return "∞" }
        if seconds == 0 { return "0s" }
        let d = seconds / 86_400
        let h = (seconds % 86_400) / 3_600
        let m = (seconds % 3_600) / 60
        let s = seconds % 60
        var parts: [String] = []
        if d > 0 { parts.append("\(d)d") }
        if h > 0 { parts.append("\(h)h") }
        if m > 0 && d == 0 { parts.append("\(m)m") }
        if s > 0 && d == 0 && h == 0 { parts.append("\(s)s") }
        return parts.prefix(2).joined(separator: " ")
    }

    static func count(_ value: Int64) -> String {
        size(value)
    }

    static func availability(_ value: Double) -> String {
        value <= 0 ? "0" : String(format: "%.3f", value)
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    static func date(_ date: Date?) -> String {
        guard let date else { return "" }
        return dateFormatter.string(from: date)
    }

    private static func trim(_ value: Double, decimals: Int) -> String {
        String(format: "%.\(decimals)f", value)
    }
  
    /// Network speed formatter.
    static func readableRate(kib: Int) -> String {
        guard kib > 0 else { return "unlimited" }
        let bytesPerSec = Double(kib) * 1024
        return ByteCountFormatter.string(
            fromByteCount: Int64(bytesPerSec),
            countStyle: .binary
        ) + "/s"
    }
}
