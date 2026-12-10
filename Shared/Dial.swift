import Foundation

/// How full the dial is: the app's ring and the widget draw the same pot the same way.
enum Dial {
    /// Brewing fills the dial over its first 6 minutes.
    static let brewSeconds: Double = 360

    /// Brewing fills over the first 6 minutes; Warming empties toward Turns off at.
    static func progress(state: String, start: Double?, until: Double?, at now: Double) -> Double {
        switch state {
        case "brewing":
            guard let start else { return 1 }
            return min(1, max(0.05, (now - start) / brewSeconds))
        case "warming":
            guard let start, let until, until > start else { return 1 }
            return min(1, max(0, (until - now) / (until - start)))
        case "waiting": return 1
        default: return 0
        }
    }
}
