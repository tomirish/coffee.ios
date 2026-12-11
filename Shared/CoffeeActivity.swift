import ActivityKit
import Foundation

/// The pot's Live Activity, started and updated by the keeper's pushes (dev.tools
/// apps/coffee/keeper.py): the name is the person whose phone it is, the state what the pot is
/// doing. The keeper names this type in its push-to-start ("attributes-type").
struct CoffeeActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// "brewing", then "ready" after the first minute of warming.
        var state: String
        /// Turns off at, in Unix seconds.
        var until: Double

        var turnsOff: Date { Date(timeIntervalSince1970: until) }
    }

    var name: String
}

/// What the card says, kept here so the tests can pin it.
enum ActivityText {
    /// "Brewing", then the app's greeting once the pot is ready: "Good morning, Julie".
    static func headline(state: String, name: String, hour: Int) -> String {
        state == "ready" ? Clock.greeting(hour: hour, name: name) : "Brewing"
    }

    static func detail(state: String) -> String? {
        state == "ready" ? "Coffee is ready" : nil
    }
}
