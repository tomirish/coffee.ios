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

    private func store(home: Place? = Place(latitude: 47.0, longitude: -122.0)) -> PlaceStore {
        let store = PlaceStore(defaults: UserDefaults(suiteName: "leaving-\(UUID())")!)
        store.home = home
        return store
    }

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

    @Test func leaveFlowSendsArrival() async throws {
        let (api, base) = api([(200, #"{"send_at": 1796238120, "to": "Tom"}"#)])
        let told = await LeaveFlow.run(store: store(), travel: { _ in 1680 }, api: api,
                                       now: Date(timeIntervalSince1970: 1796238000))
        let body = try #require(Stub.seen(base).first?.httpBody)
        #expect(try JSONSerialization.jsonObject(with: body) as? [String: Double] == ["home_at": 1796239680])
        #expect(told)
    }

    @Test func leaveFlowWithoutHomeTellsTom() async {
        let (api, base) = api([])
        let told = await LeaveFlow.run(store: store(home: nil), travel: { _ in 1680 }, api: api, now: .now)
        #expect(Stub.seen(base).isEmpty)
        #expect(!told)
    }

    @Test func leaveFlowWhenMapsFailsTellsTom() async {
        struct NoRoute: Error {}
        let (api, base) = api([])
        let told = await LeaveFlow.run(store: store(), travel: { _ in throw NoRoute() }, api: api, now: .now)
        #expect(Stub.seen(base).isEmpty)
        #expect(!told)
    }

    @Test func leaveFlowWhenKeeperFailsTellsTom() async {
        let (api, _) = api([(503, #"{"error": "down"}"#)])
        let told = await LeaveFlow.run(store: store(), travel: { _ in 1680 }, api: api, now: .now)
        #expect(!told)
    }

    @Test func watchedCirclesChangeOnlyWhenOfficesDo() {
        let a = Place(latitude: 47.1, longitude: -122.1), b = Place(latitude: 47.2, longitude: -122.2)
        let ids = [a, b].map(LeaveWatcher.identifier)
        #expect(ids == ["office-47.10000,-122.10000", "office-47.20000,-122.20000"])
        // The same offices on a relaunch: nothing removed, so the exit that woke Coffee is kept.
        #expect(LeaveWatcher.changes(watched: ids, offices: [a, b]).remove.isEmpty)
        #expect(LeaveWatcher.changes(watched: ids, offices: [a, b]).add.isEmpty)
        let moved = LeaveWatcher.changes(watched: ids, offices: [b])
        #expect(moved.remove == [ids[0]] && moved.add.isEmpty)
        let added = LeaveWatcher.changes(watched: [ids[1]], offices: [a, b])
        #expect(added.remove.isEmpty && added.add == [a])
    }
}
