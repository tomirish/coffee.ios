import Foundation

/// What the app last saw, left for the widget in the App Group. The widget never signs in: two
/// processes refreshing one Supabase session can sign the phone out (Tom, 2026-12-09).
struct Snapshot: Codable, Equatable, Sendable {
    var session: Session
    var days: [Day]
}

/// UserDefaults is thread-safe (Apple documents it so) but not marked Sendable in the SDK.
struct SnapshotStore: @unchecked Sendable {
    static let shared = SnapshotStore(defaults: UserDefaults(suiteName: "group.net.tomirish.coffee")!)

    private let defaults: UserDefaults
    private let key = "snapshot"

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    func load() -> Snapshot? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) }
    }

    func save(_ snapshot: Snapshot) {
        defaults.set(try? JSONEncoder().encode(snapshot), forKey: key)
    }

    func clear() {
        defaults.removeObject(forKey: key)
    }
}

/// One moment of the widget's timeline.
struct PotEntry: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case openCoffee, quiet, brewing, warming }

    var date: Date
    var kind: Kind
    var start: Double?
    var until: Double?
    /// The next scheduled start, for a quiet entry.
    var next: Double?
}

enum WidgetPlan {
    /// A scheduled pot with no end in the days list runs the keeper's default, 100 minutes.
    static let defaultSeconds: Double = 6000
    /// WidgetKit's practical limit; it asks again after the last entry.
    static let maxEntries = 200

    /// The pot that is on now, then the next scheduled pot, each running to its Turns off at.
    static func entries(_ snapshot: Snapshot?, now: Date, step: TimeInterval = 300) -> [PotEntry] {
        guard let snapshot else { return [PotEntry(date: now, kind: .openCoffee)] }
        let session = snapshot.session
        let t = now.timeIntervalSince1970
        var entries: [PotEntry] = []
        var quietAt = t
        if ["brewing", "warming"].contains(session.state), let until = session.until, until > t {
            entries += pot(from: t, start: session.start ?? t, until: until, brewing: session.state == "brewing", step: step)
            quietAt = until
        }
        // A next start already past (the snapshot is older than it) is not shown or planned.
        let next = session.next.flatMap { $0 > quietAt ? $0 : nil }
        entries.append(PotEntry(date: Date(timeIntervalSince1970: quietAt), kind: .quiet, next: next))
        if let next {
            let end = snapshot.days.first { $0.start == next }?.end ?? next + defaultSeconds
            entries += pot(from: next, start: next, until: end, brewing: true, step: step)
            entries.append(PotEntry(date: Date(timeIntervalSince1970: end), kind: .quiet))
        }
        return Array(entries.prefix(maxEntries))
    }

    private static func pot(from: Double, start: Double, until: Double, brewing: Bool, step: TimeInterval) -> [PotEntry] {
        stride(from: from, to: until, by: step).map { at in
            let kind: PotEntry.Kind = brewing && at < start + Dial.brewSeconds ? .brewing : .warming
            return PotEntry(date: Date(timeIntervalSince1970: at), kind: kind, start: start, until: until)
        }
    }
}
