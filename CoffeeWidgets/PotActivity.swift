import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// The pot on the lock screen and in the Dynamic Island, from the keeper's pushes: "☕ Brewing",
/// then "Good morning, Julie" with the time left, and −10 / +10 the whole time.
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
                        Text(PotActivityCard.headline(context.attributes.name, context.state)).font(.headline)
                        TimeButtons()
                    }
                }
            } compactLeading: {
                Image(systemName: "cup.and.heat.waves.fill").foregroundStyle(Color("AccentColor"))
            } compactTrailing: {
                Text(timerInterval: Date.now...max(.now, context.state.turnsOff), countsDown: true)
                    .monospacedDigit().frame(maxWidth: 52)
            } minimal: {
                Image(systemName: "cup.and.heat.waves.fill").foregroundStyle(Color("AccentColor"))
            }
        }
    }
}

struct PotActivityCard: View {
    let name: String
    let state: CoffeeActivityAttributes.ContentState

    static func headline(_ name: String, _ state: CoffeeActivityAttributes.ContentState) -> String {
        let hour = Calendar.current.component(.hour, from: .now)
        return ActivityText.headline(state: state.state, name: name, hour: hour)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("☕ " + Self.headline(name, state)).font(.headline)
                Spacer()
                Text("Turns off \(Clock.time(state.until))").font(.subheadline).monospacedDigit()
            }
            if let detail = ActivityText.detail(state: state.state) {
                HStack(spacing: 4) {
                    Text(detail + " · warm")
                    Text(timerInterval: Date.now...max(.now, state.turnsOff), countsDown: true)
                        .monospacedDigit()
                }
                .font(.subheadline).foregroundStyle(.secondary)
            }
            TimeButtons()
        }
    }
}

/// The app's own 10-minute moves, run in the app's process with its sign-in.
struct TimeButtons: View {
    var body: some View {
        HStack {
            Button(intent: LessTimeIntent()) { Label("10", systemImage: "minus") }
            Spacer()
            Button(intent: MoreTimeIntent()) { Label("10", systemImage: "plus") }
        }
        .buttonStyle(.bordered)
        .tint(Color("AccentColor"))
    }
}
