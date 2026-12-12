import CoreLocation
import Foundation
import Testing
@testable import Coffee

/// Leaving the office: the countdown card the keeper's pushes drive, and the app's three calls
/// (dev.tools apps/coffee: POST/DELETE /api/v1/leaving, POST /api/v1/leaving/send).
@Suite struct LeavingCard {
    let tokens = FakeTokens()

    private func api(_ replies: [(Int, String)]) -> (CoffeeAPI, URL) {
        let (session, base) = Stub.make(replies)
        return (CoffeeAPI(base: base, urlSession: session, tokens: tokens), base)
    }

    @Test func contentStateDecodesTheKeepersPayload() throws {
        // The keeper's content-state (keeper.py, leave and _leaving), decoded as ActivityKit does.
        let state = try JSONDecoder().decode(
            LeavingActivityAttributes.ContentState.self,
            from: Data(#"{"phase": "counting", "send_at": 1796238120, "home_at": 1796239800}"#.utf8))
        #expect(state == .init(phase: "counting", sendAt: 1796238120, homeAt: 1796239800))
    }

    @Test func headlines() {
        #expect(LeavingText.headline(phase: "counting", to: "Julie") == "Telling Julie")
        #expect(LeavingText.headline(phase: "sent", to: "Julie") == "Julie knows")
        let home = Date(timeIntervalSince1970: 1796239800)
        #expect(LeavingText.home(home) == "Home about " + home.formatted(date: .omitted, time: .shortened))
    }

    @Test func leaveSendsHomeAt() async throws {
        let (api, base) = api([(200, #"{"send_at": 1796238120, "to": "Julie"}"#)])
        let sendAt = try await Leaving.leave(homeAt: Date(timeIntervalSince1970: 1796239800), api)
        #expect(sendAt == Date(timeIntervalSince1970: 1796238120))
        let sent = try #require(Stub.seen(base).first)
        #expect("\(sent.httpMethod!) \(sent.url!.path())" == "POST /api/v1/leaving")
        let body = try #require(sent.httpBody)
        #expect(try JSONSerialization.jsonObject(with: body) as? [String: Double] == ["home_at": 1796239800])
    }

    @Test func cancelDeletes() async throws {
        let (api, base) = api([(200, #"{"ok": true}"#)])
        try await Leaving.cancel(api)
        #expect(Stub.seen(base).map { "\($0.httpMethod!) \($0.url!.path())" } == ["DELETE /api/v1/leaving"])
    }

    @Test func sendNowPosts() async throws {
        let (api, base) = api([(200, #"{"ok": true}"#)])
        try await Leaving.sendNow(api)
        #expect(Stub.seen(base).map { "\($0.httpMethod!) \($0.url!.path())" } == ["POST /api/v1/leaving/send"])
    }
}

/// Offices and home on the phone, and what happens on leaving an office.
@Suite struct LeavingOffice {
    let tokens = FakeTokens()

    private func api(_ replies: [(Int, String)]) -> (CoffeeAPI, URL) {
        let (session, base) = Stub.make(replies)
        return (CoffeeAPI(base: base, urlSession: session, tokens: tokens), base)
    }

    private let home = Place(latitude: 47.0, longitude: -122.0)

    @Test func placesPersist() {
        let defaults = UserDefaults(suiteName: "places-\(UUID())")!
        let first = PlaceStore(defaults: defaults)
        first.offices = [Place(latitude: 47.1, longitude: -122.1), Place(latitude: 47.2, longitude: -122.2)]
        first.home = Place(latitude: 47.0, longitude: -122.0)
        let again = PlaceStore(defaults: defaults)
        #expect(again.offices == [Place(latitude: 47.1, longitude: -122.1), Place(latitude: 47.2, longitude: -122.2)])
        #expect(again.home == Place(latitude: 47.0, longitude: -122.0))
        again.offices.remove(at: 0)
        #expect(PlaceStore(defaults: defaults).offices == [Place(latitude: 47.2, longitude: -122.2)])
    }

    @Test func placeKeepsItsNameAndSize() {
        let defaults = UserDefaults(suiteName: "places-\(UUID())")!
        PlaceStore(defaults: defaults).offices = [Place(name: "Office", latitude: 47.1, longitude: -122.1, radius: 400)]
        #expect(PlaceStore(defaults: defaults).offices == [Place(name: "Office", latitude: 47.1, longitude: -122.1, radius: 400)])
    }

    @Test func placeSavedBeforeSizesIs150Metres() {
        let defaults = UserDefaults(suiteName: "places-\(UUID())")!
        defaults.set(Data(#"{"offices": [{"latitude": 47.1, "longitude": -122.1}], "home": {"latitude": 47, "longitude": -122}}"#.utf8),
                     forKey: "places")
        let store = PlaceStore(defaults: defaults)
        #expect(store.offices.first?.radius == 150)
        #expect(store.offices.first?.name == "")
        #expect(store.home?.radius == 150)
    }

    @Test func circleStaysBetween100MetresAnd1Kilometre() {
        #expect(Place(latitude: 47.1, longitude: -122.1, radius: 40).radius == 100)
        #expect(Place(latitude: 47.1, longitude: -122.1, radius: 5000).radius == 1000)
        #expect(Place(latitude: 47.1, longitude: -122.1).radius == 150)
    }

    @Test func leaveFlowSendsArrival() async throws {
        let (api, base) = api([(200, #"{"send_at": 1796238120, "to": "Tom"}"#)])
        let told = await LeaveFlow.run(home: home, travel: { _ in 1680 }, api: api,
                                       now: Date(timeIntervalSince1970: 1796238000))
        let body = try #require(Stub.seen(base).first?.httpBody)
        #expect(try JSONSerialization.jsonObject(with: body) as? [String: Double] == ["home_at": 1796239680])
        #expect(told)
    }

    @Test func leaveFlowWithoutHomeTellsTom() async {
        let (api, base) = api([])
        let told = await LeaveFlow.run(home: nil, travel: { _ in 1680 }, api: api, now: .now)
        #expect(Stub.seen(base).isEmpty)
        #expect(!told)
    }

    @Test func leaveFlowWhenMapsFailsTellsTom() async {
        struct NoRoute: Error {}
        let (api, base) = api([])
        let told = await LeaveFlow.run(home: home, travel: { _ in throw NoRoute() }, api: api, now: .now)
        #expect(Stub.seen(base).isEmpty)
        #expect(!told)
    }

    @Test func leaveFlowWhenKeeperFailsTellsTom() async {
        let (api, _) = api([(503, #"{"error": "down"}"#)])
        let told = await LeaveFlow.run(home: home, travel: { _ in 1680 }, api: api, now: .now)
        #expect(!told)
    }

    /// CoreLocation aborts the app on a name it refuses ("Monitor name is not valid"), so the
    /// real names are tried against the real CLMonitor.
    @Test func monitorTakesCoffeesNames() async {
        let monitor = await CLMonitor(PlaceWatcher.monitorName)
        let office = Place(latitude: 47.1, longitude: -122.1, radius: 250)
        let id = PlaceWatcher.identifier(office)
        await monitor.add(CLMonitor.CircularGeographicCondition(
            center: CLLocationCoordinate2D(latitude: office.latitude, longitude: office.longitude), radius: office.radius),
            identifier: id, assuming: .unsatisfied)
        #expect(await monitor.identifiers.contains(id))
        await monitor.remove(id)
    }

    @Test func watchedCirclesChangeOnlyWhenOfficesDo() {
        let a = Place(latitude: 47.1, longitude: -122.1), b = Place(latitude: 47.2, longitude: -122.2)
        let ids = [a, b].map { PlaceWatcher.identifier($0) }
        #expect(ids == ["office-47.10000,-122.10000,150", "office-47.20000,-122.20000,150"])
        func wanted(_ offices: [Place], home: Place? = nil) -> [String: Place] {
            PlaceWatcher.wanted(offices: offices, home: home, homeOnly: true, choice: .activity)
        }
        // The same offices on a relaunch: nothing removed, so the exit that woke Coffee is kept.
        #expect(PlaceWatcher.changes(watched: ids, wanted: wanted([a, b])) == ([], []))
        #expect(PlaceWatcher.changes(watched: ids, wanted: wanted([b])) == ([ids[0]], []))
        #expect(PlaceWatcher.changes(watched: [ids[1]], wanted: wanted([a, b])) == ([], [ids[0]]))
        // A resized circle is replaced; a renamed one is left alone.
        let bigger = Place(latitude: 47.1, longitude: -122.1, radius: 300)
        #expect(PlaceWatcher.changes(watched: ids, wanted: wanted([bigger, b]))
                == ([ids[0]], [PlaceWatcher.identifier(bigger)]))
        let renamed = Place(name: "HQ", latitude: 47.1, longitude: -122.1)
        #expect(PlaceWatcher.changes(watched: ids, wanted: wanted([renamed, b])).add.isEmpty)
        // A moved home replaces only the home circle.
        let home = Place(latitude: 47.0, longitude: -122.0), moved = Place(latitude: 47.05, longitude: -122.0)
        let homeID = PlaceWatcher.identifier(home: home)
        #expect(homeID == "home-47.00000,-122.00000,150")
        #expect(PlaceWatcher.changes(watched: ids + [homeID], wanted: wanted([a, b], home: moved))
                == ([homeID], [PlaceWatcher.identifier(home: moved)]))
    }
}
