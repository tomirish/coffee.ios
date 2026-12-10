import SwiftUI
import WidgetKit

/// The pot as the app's ring draws it, or one quiet line when it's off.
struct PotView: View {
    let entry: PotEntry
    /// Passed in rather than read here, so the view can be drawn outside a widget to look at it.
    let family: WidgetFamily

    var body: some View {
        switch entry.kind {
        case .brewing, .warming: on
        case .quiet: quiet(entry.next.map { "Next coffee " + Clock.time($0) } ?? "Coffee")
        case .openCoffee: quiet("Open Coffee")
        }
    }

    private var title: String { entry.kind == .brewing ? "Brewing" : "Warming" }

    @ViewBuilder private var on: some View {
        if family == .systemMedium {
            HStack(spacing: 16) {
                dial.frame(width: 110, height: 110)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.title2.bold())
                    if let until = entry.until {
                        Text("Turns off at \(Clock.time(until))").font(.subheadline).monospacedDigit()
                    }
                    if let start = entry.start {
                        Text("On since \(Clock.time(start))").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
        } else {
            VStack(spacing: 6) {
                dial
                if let until = entry.until {
                    Text("Turns off at \(Clock.time(until))").font(.caption2).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
            }
        }
    }

    private var dial: some View {
        let progress = Dial.progress(state: entry.kind == .brewing ? "brewing" : "warming",
                                     start: entry.start, until: entry.until,
                                     at: entry.date.timeIntervalSince1970)
        return ZStack {
            Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 9)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(Color("AccentColor"), style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 2) {
                Image(systemName: "cup.and.heat.waves.fill").font(.title3).foregroundStyle(Color("AccentColor"))
                Text(title).font(.caption.bold())
            }
        }
        .padding(5)
    }

    private func quiet(_ text: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "cup.and.saucer").font(.title2)
            Text(text).font(.footnote).multilineTextAlignment(.center)
        }
        .foregroundStyle(.secondary)
    }
}
