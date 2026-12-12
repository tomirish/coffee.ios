import Foundation

/// How this phone wants a pot (Account, "Coffee's ready"): the Live Activity, one notification
/// at ready, or nothing. The keeper's wire values (dev.tools apps/coffee: `choice`).
enum ReadyChoice: String, Codable, CaseIterable {
    case activity, notify, off

    var label: String {
        switch self {
        case .activity: "Live Activity"
        case .notify: "Notification"
        case .off: "Off"
        }
    }
}

/// What this phone registers with the keeper beside its tokens: its choice, and whether it is
/// away from home. The only location fact that leaves the phone.
struct Delivery: Equatable, Sendable {
    var choice: ReadyChoice
    var away: Bool
}

/// The choice, "Only when I'm home" and the home circle's last state, kept on this phone.
final class ReadyStore {
    @MainActor static let shared = ReadyStore(defaults: .standard)

    private let defaults: UserDefaults
    private struct Saved: Codable {
        var choice: ReadyChoice = .activity
        var homeOnly = true
        var inside: Bool?
    }
    private var saved: Saved {
        didSet { defaults.set(try? JSONEncoder().encode(saved), forKey: "ready") }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        saved = defaults.data(forKey: "ready").flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
    }

    var choice: ReadyChoice {
        get { saved.choice }
        set { saved.choice = newValue }
    }

    var homeOnly: Bool {
        get { saved.homeOnly }
        set { saved.homeOnly = newValue }
    }

    /// Whether the home circle last said this phone is inside it; nil when never heard.
    var inside: Bool? {
        get { saved.inside }
        set { saved.inside = newValue }
    }

    /// Away only when every fact says so: home only, a Home set, location Always, and the circle
    /// last said outside. Anything else is home: a missed greeting is worse than an extra one.
    static func away(homeOnly: Bool, home: Place?, always: Bool, inside: Bool?) -> Bool {
        homeOnly && home != nil && always && inside == false
    }

    /// What to register, given the Home set on this phone and whether location is Always.
    func delivery(home: Place?, always: Bool) -> Delivery {
        Delivery(choice: choice, away: Self.away(homeOnly: homeOnly, home: home, always: always, inside: inside))
    }
}

/// The words under the choice on the Account screen.
enum ReadyText {
    /// Why it may not work as chosen, first that applies; nil when it will.
    static func footer(choice: ReadyChoice, homeOnly: Bool, homeSet: Bool, always: Bool,
                       notificationsAllowed: Bool) -> String? {
        if choice == .off { return nil }
        if choice == .notify && !notificationsAllowed { return "Notifications for Coffee are off in Settings." }
        guard homeOnly else { return nil }
        if !homeSet { return "Set Home to get it only when you're home. Until then, it comes anywhere." }
        if !always { return "Allow location Always for Coffee to know when you're home. Until then, it comes anywhere." }
        return nil
    }
}
