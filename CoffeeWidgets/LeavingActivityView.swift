import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// Leaving the office on the lock screen, the Dynamic Island and CarPlay (which shows it without
/// buttons): "Telling Julie in 1:58 · Home about 5:40", then "Julie knows".
struct LeavingActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LeavingActivityAttributes.self) { context in
            LeavingCard(to: context.attributes.to, state: context.state)
                .padding()
                .activityBackgroundTint(nil)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "car.fill").font(.title2).foregroundStyle(Color("AccentColor"))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    LeavingCountdown(state: context.state).frame(maxWidth: 70)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        Text(LeavingText.home(context.state.home)).font(.headline)
                        LeavingButtons(state: context.state)
                    }
                }
            } compactLeading: {
                Image(systemName: "car.fill").foregroundStyle(Color("AccentColor"))
            } compactTrailing: {
                LeavingCountdown(state: context.state).frame(maxWidth: 52)
            } minimal: {
                Image(systemName: "car.fill").foregroundStyle(Color("AccentColor"))
            }
        }
        .supplementalActivityFamilies([.small])
    }
}

struct LeavingCard: View {
    let to: String
    let state: LeavingActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(LeavingText.headline(phase: state.phase, to: to)).font(.headline)
                if state.phase != "sent" {
                    Text("in")
                    LeavingCountdown(state: state).font(.headline)
                }
                Spacer()
            }
            Text(LeavingText.home(state.home)).font(.subheadline).foregroundStyle(.secondary)
            LeavingButtons(state: state)
        }
    }
}

struct LeavingCountdown: View {
    let state: LeavingActivityAttributes.ContentState

    var body: some View {
        if state.phase == "sent" {
            Image(systemName: "checkmark")
        } else {
            Text(timerInterval: Date.now...max(.now, state.sends), countsDown: true).monospacedDigit()
        }
    }
}

/// Cancel and Send now while counting; none once sent. CarPlay disables them itself.
struct LeavingButtons: View {
    let state: LeavingActivityAttributes.ContentState

    var body: some View {
        if state.phase != "sent" {
            HStack {
                Button(intent: CancelLeavingIntent()) { Text("Cancel") }
                Spacer()
                Button(intent: SendLeavingNowIntent()) { Text("Send now") }
            }
            .buttonStyle(.bordered)
            .tint(Color("AccentColor"))
        }
    }
}
