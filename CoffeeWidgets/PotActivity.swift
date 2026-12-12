import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// The pot on the lock screen and in the Dynamic Island, from the keeper's pushes: "Brewing", then
/// "Coffee is ready", over the greeting, with the time left, a bar of warm time left and −10 / +10.
struct PotActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CoffeeActivityAttributes.self) { context in
            PotActivityCard(name: context.attributes.name, state: context.state)
                .padding()
                .activityBackgroundTint(nil)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "cup.and.heat.waves.fill").font(.title2).foregroundStyle(Color("AccentColor"))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(timerInterval: Date.now...max(.now, context.state.turnsOff), countsDown: true)
                        .monospacedDigit().frame(maxWidth: 70)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        Text(ActivityText.title(state: context.state.state)).font(.headline)
                        TimeButtons(offAt: nil)
                    }
                }
            } compactLeading: {
                Image(systemName: "cup.and.heat.waves.fill").foregroundStyle(Color("AccentColor"))
            } compactTrailing: {
                // A ring, not the countdown: "1:38:00" does not fit the compact spot (Tom, 2026-12-12).
                WarmRing(warm: context.state.warm ?? Date.now...max(.now, context.state.turnsOff))
            } minimal: {
                Image(systemName: "cup.and.heat.waves.fill").foregroundStyle(Color("AccentColor"))
            }
        }
    }
}

struct PotActivityCard: View {
    let name: String
    let state: CoffeeActivityAttributes.ContentState

    private var accent: Color { Color("AccentColor") }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "cup.and.heat.waves.fill")
                    .font(.title3).foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(accent, in: .rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 1) {
                    Text(ActivityText.title(state: state.state)).font(.headline)
                    Text(Clock.greeting(hour: Calendar.current.component(.hour, from: .now), name: name))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Text(timerInterval: Date.now...max(.now, state.turnsOff), countsDown: true)
                    .font(.title3.weight(.medium)).monospacedDigit().foregroundStyle(accent)
                    .multilineTextAlignment(.trailing).frame(maxWidth: 110, alignment: .trailing)
            }
            if let warm = state.warm {
                ProgressView(timerInterval: warm, countsDown: true) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .tint(accent)
            }
            TimeButtons(offAt: Clock.time(state.until))
        }
    }
}

/// The app's own 10-minute moves, run in the app's process with its sign-in, with the turn-off
/// time between them on the lock screen.
struct TimeButtons: View {
    let offAt: String?

    var body: some View {
        HStack {
            Button(intent: LessTimeIntent()) { Text("− 10 min") }
            Spacer()
            if let offAt {
                Text("Off at \(offAt)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                Spacer()
            }
            Button(intent: MoreTimeIntent()) { Text("+ 10 min") }
        }
        .buttonStyle(.bordered)
        .tint(Color("AccentColor"))
    }
}

/// The warm time left as a ring that empties, live without a push; fits every phone's island.
struct WarmRing: View {
    let warm: ClosedRange<Date>

    var body: some View {
        ProgressView(timerInterval: warm, countsDown: true) {
            EmptyView()
        } currentValueLabel: {
            EmptyView()
        }
        .progressViewStyle(.circular)
        .tint(Color("AccentColor"))
        .frame(width: 18, height: 18)
    }
}
