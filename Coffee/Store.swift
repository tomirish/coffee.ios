import Foundation
import Observation
import WidgetKit

@MainActor @Observable
final class Store {
    private(set) var session: Session?
    private(set) var today: [TodayItem] = []
    private(set) var days: [Day] = []
    private(set) var routine: Routine?
    /// True while the live stream is open.
    private(set) var live = false
    private(set) var message: String?
    /// Why the Worker refuses this account (its 403), shown in place of "Connecting…": a
    /// signed-in account without Coffee otherwise waits there for ever (2026-12-06).
    private(set) var refusal: String?
    private(set) var busy = false

    private let api: CoffeeAPI
    private let snapshots: SnapshotStore
    private let reload: @Sendable () -> Void
    /// The days have been read at least once (an empty list is also an answer).
    private var daysKnown = false
    private var streamTask: Task<Void, Never>?
    private var messageTask: Task<Void, Never>?

    init(api: CoffeeAPI, snapshots: SnapshotStore = .shared,
         reload: @escaping @Sendable () -> Void = { WidgetCenter.shared.reloadAllTimelines() }) {
        self.api = api
        self.snapshots = snapshots
        self.reload = reload
    }

    var tomorrow: Day? { days.first(where: \.nextMorning) }

    // MARK: Live updates

    func start() {
        guard streamTask == nil else { return }
        streamTask = Task { [weak self] in await self?.follow() }
    }

    func stop() {
        streamTask?.cancel()
        streamTask = nil
        live = false
    }

    private func follow() async {
        while !Task.isCancelled {
            do {
                try await api.stream { [weak self] name, data in await self?.apply(name, data) }
            } catch {}
            live = false
            guard !Task.isCancelled else { return }
            await refresh()
            try? await Task.sleep(for: .seconds(5))
        }
    }

    func apply(_ name: String, _ data: Data) {
        let decoder = CoffeeAPI.decoder
        switch name {
        case "session": session = try? decoder.decode(Session.self, from: data)
        case "today": today = (try? decoder.decode([TodayItem].self, from: data)) ?? today
        case "days":
            if let value = try? decoder.decode([Day].self, from: data) {
                days = value
                daysKnown = true
            }
        case "routine": routine = try? decoder.decode(Routine.self, from: data)
        default: return
        }
        live = true
        leaveSnapshot()
    }

    /// What the widget plans from, saved when it differs from what is stored (a sign-out clears
    /// it underneath this store); the widget re-plans only then.
    private func leaveSnapshot() {
        guard let session, daysKnown else { return }
        let snapshot = Snapshot(session: session, days: days)
        guard snapshot != snapshots.load() else { return }
        snapshots.save(snapshot)
        reload()
    }

    /// Reads everything once: after a write, and while the stream is down.
    func refresh() async {
        async let session = readSession()
        async let today = try? api.get("today", as: [TodayItem].self)
        async let days = try? api.get("days", as: [Day].self)
        async let routine = try? api.get("routine", as: Routine.self)
        let results = await (session, today, days, routine)
        if let value = results.0 { self.session = value }
        if let value = results.1 { self.today = value }
        if let value = results.2 {
            self.days = value
            daysKnown = true
        }
        if let value = results.3 { self.routine = value }
        leaveSnapshot()
    }

    /// The session, noting a refusal of the account itself; any other failure is only a miss.
    private func readSession() async -> Session? {
        do {
            let value = try await api.get("session", as: Session.self)
            refusal = nil
            return value
        } catch let error as APIError where error.status == 403 {
            refusal = error.message
            return nil
        } catch {
            return nil
        }
    }

    // MARK: Actions

    /// The ring and the button: make coffee when off, turn off otherwise.
    func toggle() async {
        switch session?.state {
        case "off": await act { try await self.api.send("POST", "session") }
        case nil, "unknown": return
        default: await act { try await self.api.send("DELETE", "session") }
        }
    }

    /// Turns off at, 10 minutes earlier or later.
    func moveUntil(minutes: Int) async {
        guard let until = session?.until else { return }
        struct Body: Encodable { var until: Double }
        await act { try await self.api.send("PUT", "session", body: Body(until: until + Double(minutes * 60))) }
    }

    func canMoveEarlier() -> Bool {
        guard let until = session?.until else { return false }
        return until - 600 >= (session?.earliest ?? 0)
    }

    func setTomorrow(on: Bool) async {
        guard let day = tomorrow else { return }
        if on {
            let start = day.weekday ? (routine?.start ?? "07:00") : "07:00"
            let end = routine.map(\.end).flatMap { $0 > start ? $0 : nil }
            await plan(day, DayPlan(start: start, end: end))
        } else {
            await plan(day, DayPlan(skip: true))
        }
    }

    func setTomorrow(start: Date) async {
        guard let day = tomorrow else { return }
        let value = Clock.hhmm(start)
        let end = day.end.map { Clock.hhmm(Date(timeIntervalSince1970: $0)) }.flatMap { $0 > value ? $0 : nil }
        await plan(day, DayPlan(start: value, end: end))
    }

    func setTomorrow(end: Date) async {
        guard let day = tomorrow, let start = day.start else { return }
        await plan(day, DayPlan(start: Clock.hhmm(Date(timeIntervalSince1970: start)), end: Clock.hhmm(end)))
    }

    func backToUsual() async {
        guard let day = tomorrow else { return }
        await act { try await self.api.send("DELETE", "days/" + day.date) }
    }

    func setRoutine(start: Date, end: Date) async {
        let routine = Routine(start: Clock.hhmm(start), end: Clock.hhmm(end))
        guard routine.end > routine.start else {
            show("The end has to be after the start")
            return
        }
        await act { try await self.api.send("PUT", "routine", body: routine) }
    }

    private func plan(_ day: Day, _ body: DayPlan) async {
        await act { try await self.api.send("PUT", "days/" + day.date, body: body) }
    }

    private func act(_ work: @escaping () async throws -> Void) async {
        busy = true
        defer { busy = false }
        do {
            try await work()
            message = nil
        } catch {
            show(error.localizedDescription)
        }
        await refresh()
    }

    private func show(_ text: String) {
        message = text
        messageTask?.cancel()
        messageTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            self?.message = nil
        }
    }
}
