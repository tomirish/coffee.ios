import ActivityKit
import Foundation

/// The pot's Live Activity, started and updated by the keeper's pushes (dev.tools
/// apps/coffee/keeper.py): the name is the person whose phone it is, the state what the pot is
/// doing. The keeper names this type in its push-to-start ("attributes-type").
struct CoffeeActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// "brewing", then "ready" after the first minute of warming.
        var state: String
        /// The pot came on at, in Unix seconds. An older keeper leaves it out: no bar then.
        var start: Double?
        /// Turns off at, in Unix seconds.
        var until: Double

        var turnsOff: Date { Date(timeIntervalSince1970: until) }

        /// The span the card's warm-time bar runs down.
        var warm: ClosedRange<Date>? {
            guard let start, start < until else { return nil }
            return Date(timeIntervalSince1970: start)...turnsOff
        }
    }

    var name: String
}

/// What the card says, kept here so the tests can pin it. The greeting under it is the app's
/// (Clock.greeting).
enum ActivityText {
    static func title(state: String) -> String {
        state == "ready" ? "Coffee is ready" : "Brewing"
    }
}
