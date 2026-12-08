import Foundation
import Testing
@testable import Coffee

// The keeper's replies, as /api/v1 sent them on 2026-12-06.
private let sessionJSON = #"{"state": "warming", "start": 1796581664, "until": 1796587664, "earliest": 1796587064, "next_restart": null, "machine_off_at": 1796587664, "next": 1796647500.0}"#
private let daysJSON = #"[{"date": "2026-12-07", "label": "Monday", "weekday": true, "start": 1796647500.0, "end": 1796661000.0, "changed": false, "next_morning": true}, {"date": "2026-12-12", "label": "Saturday", "weekday": false, "start": null, "end": null, "changed": false, "next_morning": false}]"#

@Test func decodesTheSession() throws {
    let session = try CoffeeAPI.decoder.decode(Session.self, from: Data(sessionJSON.utf8))
    #expect(session == Session(state: "warming", start: 1796581664, until: 1796587664, earliest: 1796587064, next: 1796647500))
}

@Test func decodesTheDaysAndFindsTomorrow() async throws {
    let store = await Store(api: CoffeeAPI(base: URL(string: "https://example.invalid/")!))
    await store.apply("days", Data(daysJSON.utf8))
    let tomorrow = await store.tomorrow
    #expect(tomorrow?.date == "2026-12-07")
    #expect(tomorrow?.start == 1796647500)
}

@Test func theStreamFillsTheStore() async {
    let store = await Store(api: CoffeeAPI(base: URL(string: "https://example.invalid/")!))
    await store.apply("session", Data(sessionJSON.utf8))
    await store.apply("today", Data(#"[{"ts": 1796581665, "text": "On"}]"#.utf8))
    await store.apply("routine", Data(#"{"start": "04:45", "end": "08:30"}"#.utf8))
    #expect(await store.session?.state == "warming")
    #expect(await store.today == [TodayItem(ts: 1796581665, text: "On")])
    #expect(await store.routine == Routine(start: "04:45", end: "08:30"))
    #expect(await store.live)
}

@Test func tenMinutesEarlierStopsAtTheMachinesOwnStop() async {
    let store = await Store(api: CoffeeAPI(base: URL(string: "https://example.invalid/")!))
    await store.apply("session", Data(sessionJSON.utf8))
    #expect(await store.canMoveEarlier())  // until - 600 == earliest
    await store.apply("session", Data(#"{"state": "warming", "start": 1, "until": 1000, "earliest": 900}"#.utf8))
    #expect(await !store.canMoveEarlier())
}

@Test func theParserReadsEventsAndSkipsKeepalives() {
    var parser = SSEParser()
    let lines = ["event: session", #"data: {"state": "off"}"#, "", ": keepalive", "", "event: today", "data: []", ""]
    let events = lines.compactMap { parser.feed($0) }
    #expect(events.map(\.name) == ["session", "today"])
    #expect(events.map(\.data) == [#"{"state": "off"}"#, "[]"])
}

@Test func theParserWorksWhenBlankLinesAreDropped() {
    // URLSession's line reader may not hand over the blank line between events.
    var parser = SSEParser()
    let events = ["event: days", "data: []", "event: routine", "data: {}"].compactMap { parser.feed($0) }
    #expect(events.map(\.name) == ["days", "routine"])
}

@Test func anErrorReplyGivesTheKeepersWords() throws {
    let response = HTTPURLResponse(url: URL(string: "https://example.invalid/")!, statusCode: 409, httpVersion: nil, headerFields: nil)!
    #expect(throws: APIError(message: "Switch on the machine to brew", status: 409)) {
        try CoffeeAPI.check(Data(#"{"error": "Switch on the machine to brew"}"#.utf8), response)
    }
}

@Test func timesTravelAsHoursAndMinutes() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    let date = Clock.date(hhmm: "04:45", calendar: calendar, now: Date(timeIntervalSince1970: 1796581664))
    #expect(Clock.hhmm(date, calendar: calendar) == "04:45")
    #expect(Clock.noon(of: "2026-12-07", calendar: calendar).map { Clock.hhmm($0, calendar: calendar) } == "12:00")
}

@Test(arguments: [(5, "Good morning"), (11, "Good morning"), (12, "Good afternoon"), (18, "Good evening"), (2, "Good evening")])
func greetsByTimeOfDay(hour: Int, greeting: String) {
    #expect(Clock.greeting(hour: hour) == greeting)
}
