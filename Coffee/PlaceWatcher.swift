import CoreLocation
import MapKit
import UserNotifications

/// Watches the marked offices and the home circle with CLMonitor, which wakes Coffee in the
/// background on a crossing, even after it was quit. An office exit runs LeaveFlow with the live
/// pieces; a home crossing re-registers whether this phone is away. Glue only: LeaveFlow and
/// ReadyStore hold the decisions and have the tests.
@MainActor final class PlaceWatcher {
    static let shared = PlaceWatcher()
    /// CoreLocation aborts on a name it calls invalid: "coffee-places" was one. Letters only.
    nonisolated static let monitorName = "CoffeePlaces"

    private var monitor: CLMonitor?
    private var events: Task<Void, Never>?
    // Holding a session with "Always" is what lets the exits arrive in the background.
    private var session: CLServiceSession?

    /// Starts watching, or picks up changed places or choice, then registers. Nothing wanted:
    /// nothing watched. The event stream is read first and only changed circles are touched: on a
    /// background launch for a crossing, removing the circle would drop the event that woke Coffee.
    func sync() {
        let ready = ReadyStore.shared
        let wanted = Self.wanted(offices: PlaceStore.shared.offices, home: PlaceStore.shared.home,
                                 homeOnly: ready.homeOnly, choice: ready.choice)
        guard !wanted.isEmpty else {
            stop()
            ready.inside = nil
            return deliver()
        }
        session = session ?? CLServiceSession(authorization: .always)
        Task {
            let monitor: CLMonitor
            if let existing = self.monitor {
                monitor = existing
            } else {
                monitor = await CLMonitor(Self.monitorName)
                self.monitor = monitor
            }
            if events == nil {
                events = Task {
                    do {
                        for try await event in await monitor.events {
                            if event.identifier.hasPrefix("home-") {
                                ReadyStore.shared.inside = Self.inside(event.state)
                                deliver()
                            } else if event.state == .unsatisfied && event.identifier.hasPrefix("office-") {
                                await leave()
                            }
                        }
                    } catch {}
                }
            }
            let change = Self.changes(watched: await monitor.identifiers, wanted: wanted)
            for id in change.remove { await monitor.remove(id) }
            // A new home circle counts as home until it says otherwise.
            if change.add.contains(where: { $0.hasPrefix("home-") }) || change.remove.contains(where: { $0.hasPrefix("home-") }) {
                ready.inside = nil
            }
            for id in change.add {
                guard let place = wanted[id] else { continue }
                let center = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
                let circle = CLMonitor.CircularGeographicCondition(center: center, radius: place.radius)
                await monitor.add(circle, identifier: id, assuming: id.hasPrefix("home-") ? .satisfied : .unsatisfied)
            }
            deliver()
        }
    }

    /// Registers this phone's choice and whether it is away, from what is set on it now.
    func deliver() {
        PushTokens.shared.deliver(ReadyStore.shared.delivery(
            home: PlaceStore.shared.home, always: CLLocationManager().authorizationStatus == .authorizedAlways))
    }

    /// Inside or outside the home circle; nil when CoreLocation does not know, which counts as home.
    nonisolated static func inside(_ state: CLMonitor.Event.State) -> Bool? {
        switch state {
        case .satisfied: true
        case .unsatisfied: false
        default: nil
        }
    }

    /// A circle's name, from its centre and size, so the same circle keeps the same name and a
    /// moved or resized one is replaced. Renaming a place leaves its circle alone.
    nonisolated static func identifier(_ office: Place) -> String {
        String(format: "office-%.5f,%.5f,%.0f", office.latitude, office.longitude, office.radius)
    }

    /// The home circle's name, the same shape as an office's.
    nonisolated static func identifier(home: Place) -> String {
        String(format: "home-%.5f,%.5f,%.0f", home.latitude, home.longitude, home.radius)
    }

    /// Every circle to watch, by name: each office, and home only when this phone wants the pot
    /// only at home and a Home is set.
    nonisolated static func wanted(offices: [Place], home: Place?, homeOnly: Bool, choice: ReadyChoice) -> [String: Place] {
        var wanted = Dictionary(offices.map { (identifier($0), $0) }, uniquingKeysWith: { first, _ in first })
        if let home, homeOnly, choice != .off { wanted[identifier(home: home)] = home }
        return wanted
    }

    /// Which circles to drop and which to add, given what is watched now.
    nonisolated static func changes(watched: [String], wanted: [String: Place]) -> (remove: [String], add: [String]) {
        (watched.filter { wanted[$0] == nil }, wanted.keys.filter { !watched.contains($0) }.sorted())
    }

    func stop() {
        events?.cancel()
        events = nil
        session = nil
        if let monitor { Task { for id in await monitor.identifiers { await monitor.remove(id) } } }
    }

    private func leave() async {
        guard await !LeaveFlow.run(home: PlaceStore.shared.home, travel: Self.drive, api: .live, now: .now) else { return }
        let content = UNMutableNotificationContent()
        content.title = "Coffee"
        content.body = LeaveFlow.failed
        try? await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "leaving-failed", content: content, trigger: nil))
    }

    /// The drive home from here, as Apple Maps estimates it.
    private static func drive(to home: Place) async throws -> TimeInterval {
        let request = MKDirections.Request()
        request.source = .forCurrentLocation()
        request.destination = MKMapItem(location: CLLocation(latitude: home.latitude, longitude: home.longitude), address: nil)
        request.transportType = .automobile
        return try await MKDirections(request: request).calculateETA().expectedTravelTime
    }

    /// Where the phone is now, for marking an office or home.
    static func here() async -> Place? {
        do {
            for try await update in CLLocationUpdate.liveUpdates() {
                if let location = update.location {
                    return Place(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
                }
            }
        } catch {}
        return nil
    }
}
