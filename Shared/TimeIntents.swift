import AppIntents

// The Live Activity's −10 / +10. The card's buttons name these, so the widget extension sees the
// types; iOS runs a LiveActivityIntent in the app's own process, so only the app's build does the
// work, with the app's one sign-in (the extension never signs in).

struct MoreTimeIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "10 minutes more"
    static let isDiscoverable = false

    @MainActor func perform() async throws -> some IntentResult {
        #if !WIDGETS
        _ = await CoffeeActions.moveUntil(minutes: 10, .live)
        #endif
        return .result()
    }
}

struct LessTimeIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "10 minutes less"
    static let isDiscoverable = false

    @MainActor func perform() async throws -> some IntentResult {
        #if !WIDGETS
        _ = await CoffeeActions.moveUntil(minutes: -10, .live)
        #endif
        return .result()
    }
}
