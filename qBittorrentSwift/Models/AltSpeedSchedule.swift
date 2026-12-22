import Foundation

/// When qBittorrent's scheduler turns the alternative speed limits on by itself.
struct AltSpeedSchedule: Equatable {
    enum Days: Int, CaseIterable, Identifiable {
        case everyDay, weekdays, weekends
        var id: Int { rawValue }
        var label: String {
            switch self {
            case .everyDay: "Every day"
            case .weekdays: "Weekdays"
            case .weekends: "Weekends"
            }
        }
    }

    var startMinute: Int   // minutes after midnight
    var endMinute: Int
    var days: Days

    /// A period may cross midnight (22:00–06:00). It then belongs to the day it started on, so
    /// a weekday period that starts on Friday still runs into Saturday morning.
    func isActive(at date: Date, calendar: Calendar = .current) -> Bool {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        if startMinute == endMinute { return includes(date, calendar) }   // the whole day
        if startMinute < endMinute {
            return minute >= startMinute && minute < endMinute && includes(date, calendar)
        }
        if minute >= startMinute { return includes(date, calendar) }
        guard minute < endMinute, let dayBefore = calendar.date(byAdding: .day, value: -1, to: date) else { return false }
        return includes(dayBefore, calendar)
    }

    private func includes(_ date: Date, _ calendar: Calendar) -> Bool {
        switch days {
        case .everyDay: true
        case .weekdays: !calendar.isDateInWeekend(date)
        case .weekends: calendar.isDateInWeekend(date)
        }
    }
}
