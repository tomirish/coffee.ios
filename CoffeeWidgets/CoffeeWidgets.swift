import SwiftUI
import WidgetKit

extension PotEntry: TimelineEntry {}

/// Plans from the snapshot the app leaves; never signs in, never fetches.
struct PotProvider: TimelineProvider {
    func placeholder(in context: Context) -> PotEntry {
        PotEntry(date: .now, kind: .warming, start: Date.now.timeIntervalSince1970 - 1800,
                 until: Date.now.timeIntervalSince1970 + 3600)
    }

    func getSnapshot(in context: Context, completion: @escaping (PotEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : plan().first ?? placeholder(in: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PotEntry>) -> Void) {
        completion(Timeline(entries: plan(), policy: .atEnd))
    }

    private func plan() -> [PotEntry] {
        WidgetPlan.entries(SnapshotStore.shared.load(), now: .now)
    }
}

struct PotWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "net.tomirish.coffee.pot", provider: PotProvider()) { entry in
            FamilyPotView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Coffee")
        .description("The pot while it's on: Brewing or Warming, and when it turns off.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct FamilyPotView: View {
    let entry: PotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View { PotView(entry: entry, family: family) }
}

@main
struct CoffeeWidgets: WidgetBundle {
    var body: some Widget {
        PotWidget()
        PotActivity()
        LeavingActivity()
    }
}
