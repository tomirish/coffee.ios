import CoreLocation
import MapKit
import UserNotifications

/// Watches the marked offices with CLMonitor, which wakes Coffee in the background on an exit,
/// even after it was quit, and runs LeaveFlow with the live pieces. Glue only: LeaveFlow holds the
/// decisions and has the tests.
@MainActor final class LeaveWatcher {
    static let shared = LeaveWatcher()
    /// CoreLocation aborts on a name it calls invalid: "coffee-places" was one. Letters only.
    nonisolated static let monitorName = "CoffeePlaces"

    private var monitor: CLMonitor?
    private var events: Task<Void, Never>?
    // Holding a session with "Always" is what lets the exits arrive in the background.
    private var session: CLServiceSession?

    /// Starts watching, or picks up changed offices. Nothing marked: nothing watched.
    /// The event stream is read first and only changed circles are touched: on a background launch
    /// for an exit, removing the circle would drop the exit that woke Coffee.
    func sync() {
        let offices = PlaceStore.shared.offices
        guard !offices.isEmpty else { return stop() }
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
                        for try await event in await monitor.events
                        where event.state == .unsatisfied && event.identifier.hasPrefix("office-") {
                            await leave()
                        }
                    } catch {}
                }
            }
            let change = Self.changes(watched: await monitor.identifiers, offices: offices)
            for id in change.remove { await monitor.remove(id) }
            for office in change.add {
                let center = CLLocationCoordinate2D(latitude: office.latitude, longitude: office.longitude)
                let circle = CLMonitor.CircularGeographicCondition(center: center, radius: office.radius)
                await monitor.add(circle, identifier: Self.identifier(office), assuming: .unsatisfied)
            }
        }
    }

    /// A circle's name, from its centre and size, so the same circle keeps the same name and a
    /// moved or resized one is replaced. Renaming a place leaves its circle alone.
    nonisolated static func identifier(_ office: Place) -> String {
        String(format: "office-%.5f,%.5f,%.0f", office.latitude, office.longitude, office.radius)
    }

    /// Which circles to drop and which offices to add, given what is watched now.
    nonisolated static func changes(watched: [String], offices: [Place]) -> (remove: [String], add: [Place]) {
        let wanted = Set(offices.map(identifier))
        return (watched.filter { !wanted.contains($0) }, offices.filter { !watched.contains(identifier($0)) })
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
