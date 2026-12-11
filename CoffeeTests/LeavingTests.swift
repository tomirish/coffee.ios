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
