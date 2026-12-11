import ActivityKit
import AppIntents

// The leaving card's Cancel and Send now. Like the pot card's −10 / +10, iOS runs them in the
// app's own process with its one sign-in; the widget extension only names the types.

struct CancelLeavingIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Don't send"
    static let isDiscoverable = false

    @MainActor func perform() async throws -> some IntentResult {
        #if !WIDGETS
        try? await Leaving.cancel(.live)
        for card in Activity<LeavingActivityAttributes>.activities {
            await card.end(nil, dismissalPolicy: .immediate)
        }
        #endif
        return .result()
    }
}

struct SendLeavingNowIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Send now"
    static let isDiscoverable = false

    @MainActor func perform() async throws -> some IntentResult {
        #if !WIDGETS
        try? await Leaving.sendNow(.live)
        #endif
        return .result()
    }
}
