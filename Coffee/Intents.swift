import AppIntents
import Foundation

/// What Siri and Shortcuts can do, each the same request the screen sends, answered in a sentence.
enum CoffeeActions {
    static func make(_ api: CoffeeAPI) async -> String {
        await answer("Coffee's on.") { try await api.send("POST", "session") }
    }

    static func turnOff(_ api: CoffeeAPI) async -> String {
        await answer("Coffee's off.") { try await api.send("DELETE", "session") }
    }

    /// Tomorrow's start only; the keeper keeps the usual end.
    static func tomorrow(at time: Date, _ api: CoffeeAPI, now: Date = .now, calendar: Calendar = .current) async -> String {
        guard let day = calendar.date(byAdding: .day, value: 1, to: now) else { return "Couldn't work out tomorrow." }
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        let date = String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
        let shown = time.formatted(Date.FormatStyle(date: .omitted, time: .shortened, calendar: calendar, timeZone: calendar.timeZone))
        return await answer("Coffee tomorrow at \(shown).") {
            try await api.send("PUT", "days/" + date, body: DayPlan(start: Clock.hhmm(time, calendar: calendar)))
        }
    }

    /// Turns off at, 10 minutes at a time: the keeper's own steps, from the pot's current end.
    static func moveUntil(minutes: Int, _ api: CoffeeAPI) async -> String {
        struct Until: Encodable { var until: Double }
        let done = minutes > 0 ? "Turns off \(minutes) minutes later." : "Turns off \(-minutes) minutes earlier."
        return await answer(done) {
            guard let until = try await api.get("session", as: Session.self).until else {
                throw APIError(message: "Coffee's off.")
            }
            try await api.send("PUT", "session", body: Until(until: until + Double(minutes * 60)))
        }
    }

    /// Done, the keeper's own words when it refused, or the way back in when signed out.
    private static func answer(_ done: String, _ work: () async throws -> Void) async -> String {
        do {
            try await work()
            return done
        } catch let error as APIError where error == .signedOut {
            return "Open Coffee to sign in"
        } catch {
            return error.localizedDescription
        }
    }
}

struct MakeCoffeeIntent: AppIntent {
    static let title: LocalizedStringResource = "Make coffee"
    static let openAppWhenRun = false

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: await CoffeeActions.make(.live)))
    }
}

struct TurnOffCoffeeIntent: AppIntent {
    static let title: LocalizedStringResource = "Turn off coffee"
    static let openAppWhenRun = false

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: await CoffeeActions.turnOff(.live)))
    }
}

struct CoffeeTomorrowIntent: AppIntent {
    static let title: LocalizedStringResource = "Coffee tomorrow at"
    static let openAppWhenRun = false

    @Parameter(title: "Time", kind: .time, requestValueDialog: "What time?")
    var time: Date

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: await CoffeeActions.tomorrow(at: time, .live)))
    }
}

/// Siri knows these without setup. A time cannot be part of a spoken phrase, so "Coffee
/// tomorrow" asks for it.
struct CoffeeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: MakeCoffeeIntent(), phrases: ["Make coffee in \(.applicationName)"],
                    shortTitle: "Make coffee", systemImageName: "cup.and.saucer.fill")
        AppShortcut(intent: TurnOffCoffeeIntent(), phrases: ["Turn off coffee in \(.applicationName)"],
                    shortTitle: "Turn off coffee", systemImageName: "power")
        AppShortcut(intent: CoffeeTomorrowIntent(), phrases: ["Coffee tomorrow in \(.applicationName)"],
                    shortTitle: "Coffee tomorrow", systemImageName: "alarm")
    }
}
