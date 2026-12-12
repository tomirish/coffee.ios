import Foundation
import Testing
@testable import Coffee

/// The Live Activity: what the keeper's pushes carry, what the card says, how a phone registers,
/// and the lock screen's −10 / +10.
@Suite struct LiveActivity {
    let tokens = FakeTokens()

    private func api(_ replies: [(Int, String)]) -> (CoffeeAPI, URL) {
        let (session, base) = Stub.make(replies)
        return (CoffeeAPI(base: base, urlSession: session, tokens: tokens), base)
    }

    @Test func contentStateDecodesTheKeepersPayload() throws {
        // The keeper's content-state (dev.tools apps/coffee/keeper.py, _tell).
        let state = try JSONDecoder().decode(
            CoffeeActivityAttributes.ContentState.self,
            from: Data(#"{"state": "ready", "start": 1796224500, "until": 1796238000}"#.utf8))
        #expect(state == .init(state: "ready", start: 1796224500, until: 1796238000))
        #expect(state.turnsOff == Date(timeIntervalSince1970: 1796238000))
        #expect(state.warm == Date(timeIntervalSince1970: 1796224500)...Date(timeIntervalSince1970: 1796238000))
    }

    @Test func contentStateFromAnOlderKeeperHasNoBar() throws {
        let state = try JSONDecoder().decode(
            CoffeeActivityAttributes.ContentState.self, from: Data(#"{"state": "brewing", "until": 1796238000}"#.utf8))
        #expect(state.start == nil)
        #expect(state.warm == nil)
    }

    @Test func cardWording() {
        #expect(ActivityText.title(state: "ready") == "Coffee is ready")
        #expect(ActivityText.title(state: "brewing") == "Brewing")
        #expect(Clock.greeting(hour: 6, name: "Julie") == "Good morning, Julie")
    }

    @Test func registerSendsTokens() async throws {
        let (api, base) = api([(200, #"{"ok": true}"#)])
        let tokens = PushTokenSet(start: Data([0xab, 0x01]), activity: Data([0x0f]), leavingStart: Data([0x0a]),
                                  leaving: Data([0x0b]), notify: Data([0x0c]))
        try await Pushes.register(device: "3F2A-11", tokens: tokens, delivery: Delivery(choice: .activity, away: false), api)
        let sent = try #require(Stub.seen(base).first)
        #expect("\(sent.httpMethod!) \(sent.url!.path())" == "PUT /api/v1/devices/3F2A-11")
        let body = try #require(sent.httpBody)
        #expect(try JSONSerialization.jsonObject(with: body) as? NSDictionary
                == ["start_token": "ab01", "activity_token": "0f", "leaving_start_token": "0a",
                    "leaving_token": "0b", "notify_token": "0c", "choice": "activity", "away": false])
    }

    @Test func registerWithoutAnActivitySendsTheStartTokenOnly() async throws {
        let (api, base) = api([(200, #"{"ok": true}"#)])
        try await Pushes.register(device: "p1", tokens: PushTokenSet(start: Data([0xff])),
                                  delivery: Delivery(choice: .activity, away: false), api)
        let body = try #require(Stub.seen(base).first?.httpBody)
        #expect(try JSONSerialization.jsonObject(with: body) as? NSDictionary
                == ["start_token": "ff", "choice": "activity", "away": false])
    }

    @Test func registerSendsTheChoiceAndAway() async throws {
        let (api, base) = api([(200, #"{"ok": true}"#)])
        try await Pushes.register(device: "p1", tokens: PushTokenSet(start: Data([0xff])),
                                  delivery: Delivery(choice: .notify, away: true), api)
        let body = try #require(Stub.seen(base).first?.httpBody)
        #expect(try JSONSerialization.jsonObject(with: body) as? NSDictionary
                == ["start_token": "ff", "choice": "notify", "away": true])
    }

    /// A failed registration is tried again: a lost "home" would leave the phone silent for
    /// every pot until Coffee next runs.
    @Test func registerRetriesAFailure() async throws {
        let (api, base) = api([(500, #"{"error": "down"}"#), (200, #"{"ok": true}"#)])
        try await Pushes.register(device: "p1", tokens: PushTokenSet(start: Data([0xff])),
                                  delivery: Delivery(choice: .activity, away: false), api, waits: [.zero])
        #expect(Stub.seen(base).count == 2)
    }

    @Test func registerGivesUpAfterTheLastWait() async throws {
        let (api, base) = api([(500, "{}"), (500, "{}"), (200, #"{"ok": true}"#)])
        await #expect(throws: (any Error).self) {
            try await Pushes.register(device: "p1", tokens: PushTokenSet(start: Data([0xff])),
                                      delivery: Delivery(choice: .activity, away: false), api, waits: [.zero])
        }
        #expect(Stub.seen(base).count == 2)
    }

    /// Notifications turned off in Settings after they were allowed: the token is not sent, so the
    /// keeper counts the missed greeting instead of Apple quietly dropping it.
    @Test func deniedNotificationsSendNoNotifyToken() {
        let tokens = PushTokenSet(start: Data([0xff]), notify: Data([0x0c]))
        #expect(Pushes.allowing(tokens, notifications: false).notify == nil)
        #expect(Pushes.allowing(tokens, notifications: true).notify == Data([0x0c]))
    }

    @Test func signOutForgetsThePhone() async throws {
        let (api, base) = api([(200, #"{"ok": true}"#)])
        try await Pushes.forget(device: "p1", api)
        #expect(Stub.seen(base).map { "\($0.httpMethod!) \($0.url!.path())" } == ["DELETE /api/v1/devices/p1"])
    }

    @Test func moreTimeMovesUntilTenMinutes() async throws {
        let (api, base) = api([(200, #"{"state": "warming", "until": 1000}"#), (200, "{}")])
        #expect(await CoffeeActions.moveUntil(minutes: 10, api) == "Turns off 10 minutes later.")
        let sent = Stub.seen(base)
        #expect(sent.map { "\($0.httpMethod!) \($0.url!.path())" } == ["GET /api/v1/session", "PUT /api/v1/session"])
        let body = try #require(sent.last?.httpBody)
        #expect(try JSONSerialization.jsonObject(with: body) as? [String: Double] == ["until": 1600])
    }

    @Test func lessTimeTheKeeperRefusesSaysWhy() async {
        let (api, _) = api([(200, #"{"state": "warming", "until": 1000}"#),
                            (409, #"{"error": "The machine can't turn off earlier"}"#)])
        #expect(await CoffeeActions.moveUntil(minutes: -10, api) == "The machine can't turn off earlier")
    }

    @Test func noPotNoMove() async {
        let (api, base) = api([(200, #"{"state": "off"}"#)])
        #expect(await CoffeeActions.moveUntil(minutes: 10, api) == "Coffee's off.")
        #expect(Stub.seen(base).count == 1)
    }
}
