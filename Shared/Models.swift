import Foundation

// The keeper's /api/v1 resources, shared by the app and the widget. Times are Unix seconds; the
// routine takes "HH:MM" strings.

struct Session: Codable, Equatable, Sendable {
    /// unknown (plug not answering), off, brewing, warming, or waiting (machine switched off).
    var state: String
    var start: Double?
    /// Turns off at.
    var until: Double?
    /// The earliest Turns off at the machine allows.
    var earliest: Double?
    /// The next scheduled start.
    var next: Double?
}

struct TodayItem: Codable, Equatable, Hashable, Sendable {
    var ts: Double
    var text: String
}

struct Day: Codable, Equatable, Sendable {
    var date: String
    var label: String
    var weekday: Bool
    var start: Double?
    var end: Double?
    var changed: Bool
    var nextMorning: Bool
}

struct Routine: Codable, Equatable, Sendable {
    var start: String
    var end: String
}
