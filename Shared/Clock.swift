import Foundation

/// Formatting shared by the screens, kept here so the tests can pin it.
enum Clock {
    /// "Good morning, Julie", or the plain greeting before the account has a name.
    static func greeting(hour: Int, name: String?) -> String {
        name.map { "\(greeting(hour: hour)), \($0)" } ?? greeting(hour: hour)
    }

    static func greeting(hour: Int) -> String {
        switch hour {
        case 4..<12: "Good morning"
        case 12..<17: "Good afternoon"
        default: "Good evening"
        }
    }

    /// "HH:MM" in the phone's time zone, the shape the keeper takes.
    static func hhmm(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// The date today at "HH:MM", for the time pickers.
    static func date(hhmm: String, calendar: Calendar = .current, now: Date = .now) -> Date {
        let parts = hhmm.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return now }
        return calendar.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: now) ?? now
    }

    /// Noon on a keeper date ("2026-12-07").
    static func noon(of date: String, calendar: Calendar = .current) -> Date? {
        let parts = date.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    static func time(_ seconds: Double) -> String {
        Date(timeIntervalSince1970: seconds).formatted(date: .omitted, time: .shortened)
    }

    static func time(hhmm: String) -> String {
        date(hhmm: hhmm).formatted(date: .omitted, time: .shortened)
    }
}
