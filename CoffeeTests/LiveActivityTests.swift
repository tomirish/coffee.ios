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
            from: Data(#"{"state": "ready", "until": 1796238000}"#.utf8))
        #expect(state == .init(state: "ready", until: 1796238000))
        #expect(state.turnsOff == Date(timeIntervalSince1970: 1796238000))
    }

    @Test func greetingForReady() {
        #expect(ActivityText.headline(state: "ready", name: "Julie", hour: 6) == "Good morning, Julie")
        #expect(ActivityText.headline(state: "ready", name: "Tom", hour: 19) == "Good evening, Tom")
        #expect(ActivityText.headline(state: "brewing", name: "Julie", hour: 6) == "Brewing")
        #expect(ActivityText.detail(state: "ready") == "Coffee is ready")
        #expect(ActivityText.detail(state: "brewing") == nil)
    }

    @Test func registerSendsTokens() async throws {
        let (api, base) = api([(200, #"{"ok": true}"#)])
        let tokens = PushTokenSet(start: Data([0xab, 0x01]), activity: Data([0x0f]), leavingStart: Data([0x0a]),
                                  leaving: Data([0x0b]), notify: Data([0x0c]))
        try await Pushes.register(device: "3F2A-11", tokens: tokens, api)
        let sent = try #require(Stub.seen(base).first)
        #expect("\(sent.httpMethod!) \(sent.url!.path())" == "PUT /api/v1/devices/3F2A-11")
        let body = try #require(sent.httpBody)
        #expect(try JSONSerialization.jsonObject(with: body) as? [String: String]
                == ["start_token": "ab01", "activity_token": "0f", "leaving_start_token": "0a",
                    "leaving_token": "0b", "notify_token": "0c"])
    }

    @Test func registerWithoutAnActivitySendsTheStartTokenOnly() async throws {
        let (api, base) = api([(200, #"{"ok": true}"#)])
        try await Pushes.register(device: "p1", tokens: PushTokenSet(start: Data([0xff])), api)
        let body = try #require(Stub.seen(base).first?.httpBody)
        #expect(try JSONSerialization.jsonObject(with: body) as? [String: String] == ["start_token": "ff"])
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
