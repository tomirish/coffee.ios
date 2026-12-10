import Foundation
import Testing
@testable import Coffee

private func pot(_ state: String, start: Double? = nil, until: Double? = nil, next: Double? = nil) -> Session {
    Session(state: state, start: start, until: until, earliest: nil, next: next)
}

private func morning(start: Double, end: Double?) -> Day {
    Day(date: "2026-12-10", label: "Thursday", weekday: true, start: start, end: end, changed: false, nextMorning: true)
}

private func plan(_ snapshot: Snapshot?, now: Double = 0, step: TimeInterval = 300) -> [PotEntry] {
    WidgetPlan.entries(snapshot, now: Date(timeIntervalSince1970: now), step: step)
}

private func times(_ entries: [PotEntry]) -> [Double] { entries.map(\.date.timeIntervalSince1970) }

/// What the widget shows over time, planned from the app's last snapshot alone.
@Suite struct WidgetTimeline {
    @Test func snapshotRoundTrips() throws {
        let store = SnapshotStore(defaults: try #require(UserDefaults(suiteName: UUID().uuidString)))
        let snapshot = Snapshot(session: pot("warming", start: 0, until: 900), days: [morning(start: 3600, end: 4800)])
        store.save(snapshot)
        #expect(store.load() == snapshot)
        store.clear()
        #expect(store.load() == nil)
    }

    @Test func noSnapshotSaysOpenCoffee() {
        #expect(plan(nil).map(\.kind) == [.openCoffee])
    }

    @Test func warmingPotRunsToUntilThenQuiet() {
        let entries = plan(Snapshot(session: pot("warming", start: -600, until: 900), days: []))
        #expect(times(entries) == [0, 300, 600, 900])
        #expect(entries.map(\.kind) == [.warming, .warming, .warming, .quiet])
    }

    @Test func brewingTurnsToWarmingAfterSixMinutes() {
        let entries = plan(Snapshot(session: pot("brewing", start: 0, until: 1200), days: []))
        #expect(entries.map(\.kind) == [.brewing, .brewing, .warming, .warming, .quiet])
    }

    @Test func stalePotEndsAtItsUntil() {
        let entries = plan(Snapshot(session: pot("warming", start: 0, until: 100), days: []), now: 500)
        #expect(entries.map(\.kind) == [.quiet])
        #expect(times(entries) == [500])
    }

    @Test func nextScheduledPotIsPlanned() throws {
        let entries = plan(Snapshot(session: pot("off", next: 3600), days: [morning(start: 3600, end: 4800)]))
        #expect(entries.first?.kind == .quiet)
        #expect(entries.first?.next == 3600)
        let brewing = try #require(entries.first { $0.kind == .brewing })
        #expect(brewing.date.timeIntervalSince1970 == 3600)
        #expect(brewing.until == 4800)
        #expect(entries.last?.kind == .quiet)
        #expect(entries.last?.date.timeIntervalSince1970 == 4800)
    }

    @Test func scheduledPotWithoutEndRunsOneHundredMinutes() {
        let entries = plan(Snapshot(session: pot("off", next: 3600), days: []))
        #expect(entries.last?.kind == .quiet)
        #expect(entries.last?.date.timeIntervalSince1970 == 9600)  // 3600 + 6000
    }

    @Test func entriesAreCapped() {
        let entries = plan(Snapshot(session: pot("warming", start: 0, until: 86_400), days: []), step: 60)
        #expect(entries.count == 200)
    }
}
