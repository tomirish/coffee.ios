import Foundation
import Testing
@testable import Coffee

/// Siri and Shortcuts do what the screen does, through the same API paths.
@Suite struct Shortcuts {
    let tokens = FakeTokens()

    private func api(_ replies: [(Int, String)]) -> (CoffeeAPI, URL) {
        let (session, base) = Stub.make(replies)
        return (CoffeeAPI(base: base, urlSession: session, tokens: tokens), base)
    }

    @Test func makeCoffeeStartsASession() async {
        let (api, base) = api([(200, "{}")])
        #expect(await CoffeeActions.make(api) == "Coffee's on.")
        #expect(Stub.seen(base).map { "\($0.httpMethod!) \($0.url!.path())" } == ["POST /api/v1/session"])
    }

    @Test func makeCoffeeSendsJSONTheKeeperAccepts() async throws {
        // The keeper answers 415 "send JSON" to a POST or PUT without a JSON body.
        let (api, base) = api([(200, "{}")])
        _ = await CoffeeActions.make(api)
        let sent = try #require(Stub.seen(base).first)
        #expect(sent.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(sent.httpBody == Data("{}".utf8))
    }

    @Test func turnOffEndsTheSession() async {
        let (api, base) = api([(200, "{}")])
        #expect(await CoffeeActions.turnOff(api) == "Coffee's off.")
        #expect(Stub.seen(base).map { "\($0.httpMethod!) \($0.url!.path())" } == ["DELETE /api/v1/session"])
    }

    @Test func tomorrowAtPlansTomorrowsStartOnly() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 21)))
        let time = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 6, minute: 30)))
        let (api, base) = api([(200, "{}")])
        let answer = await CoffeeActions.tomorrow(at: time, api, now: now, calendar: calendar)
        // iOS puts a narrow no-break space before AM.
        #expect(answer.replacingOccurrences(of: "\u{202F}", with: " ") == "Coffee tomorrow at 6:30 AM.")
        let sent = try #require(Stub.seen(base).first)
        #expect("\(sent.httpMethod!) \(sent.url!.path())" == "PUT /api/v1/days/2026-12-08")
        let body = try #require(sent.httpBody)
        #expect(try JSONSerialization.jsonObject(with: body) as? [String: String] == ["start": "06:30"])
    }

    @Test func theKeepersWordsBecomeTheAnswer() async {
        let (api, _) = api([(409, #"{"error": "Coffee is already on"}"#)])
        #expect(await CoffeeActions.make(api) == "Coffee is already on")
    }

    @Test func signedOutSaysToOpenTheApp() async {
        let (api, _) = api([(401, #"{"error": "sign in"}"#), (401, #"{"error": "sign in"}"#)])
        #expect(await CoffeeActions.make(api) == "Open Coffee to sign in")
    }

    @MainActor @Test func theShortcutsShareTheAppsSignIn() {
        #expect(CoffeeAPI.live.tokens as? Account === Account.shared)
    }
}
