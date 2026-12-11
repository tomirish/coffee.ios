import ActivityKit
import Foundation

/// Leaving the office: the countdown card on the sender's phone, started and updated by the
/// keeper's pushes (dev.tools apps/coffee/keeper.py, `leave`). `to` is who will be told; the keeper
/// names this type in its push-to-start ("attributes-type").
struct LeavingActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// "counting" until the message goes, then "sent".
        var phase: String
        /// When the message goes, and the arrival time it carries, in Unix seconds.
        var sendAt: Double
        var homeAt: Double

        enum CodingKeys: String, CodingKey {
            case phase
            case sendAt = "send_at"
            case homeAt = "home_at"
        }

        var sends: Date { Date(timeIntervalSince1970: sendAt) }
        var home: Date { Date(timeIntervalSince1970: homeAt) }
    }

    var to: String
}

/// What the card says, kept here so the tests can pin it.
enum LeavingText {
    static func headline(phase: String, to: String) -> String {
        phase == "sent" ? "\(to) knows" : "Telling \(to)"
    }

    static func home(_ date: Date) -> String {
        "Home about " + date.formatted(date: .omitted, time: .shortened)
    }
}
