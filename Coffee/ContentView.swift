import SwiftUI

struct ContentView: View {
    let store: Store
    let account: Account

    var body: some View {
        // The account button lives in the toolbar, where iOS places and sizes it on every phone.
        NavigationStack {
        GeometryReader { geometry in
            if geometry.size.width >= 640 && geometry.size.width > geometry.size.height {
                // The Duo opened wide: Apple's split puts the ring on one side of the fold and
                // the day on the other, and owns the fold, the insets and the resizing. Held
                // upright the open Duo is still 640+ wide, but the split then showed only the
                // ring, so a portrait window keeps the one scrolling column.
                DuoSplit(
                    primary: Pane(store: store) { NowColumn(store: store, account: account) },
                    secondary: Pane(store: store) { DayColumn(store: store) }
                )
                .ignoresSafeArea(edges: .bottom)
            } else {
                Pane(store: store) {
                    VStack(spacing: 28) {
                        NowColumn(store: store, account: account)
                        DayColumn(store: store)
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { AccountButton(account: account) }
        }
        }
        .tint(.accentColor)
    }
}

/// One scrolling pane: the grouped background, pull to refresh, and the page padding.
struct Pane<Content: View>: View {
    let store: Store
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            content.padding(20)
        }
        .background(Color(.systemGroupedBackground))
        .refreshable { await store.refresh() }
    }
}

/// The open Duo's two halves through `UIArrangementViewController` (iOS 27.1): a split, half each.
/// SwiftUI has no arrangement view of its own, so each half is hosted.
struct DuoSplit<Primary: View, Secondary: View>: UIViewControllerRepresentable {
    let primary: Primary
    let secondary: Secondary

    func makeUIViewController(context: Context) -> UIArrangementViewController {
        let arrangement = UIArrangementViewController()
        arrangement.setViewController(host(primary), for: .primary)
        arrangement.setViewController(host(secondary), for: .secondary)
        var split = UISplitArrangement.split.axes(.horizontal)
        var half = split.defaultViewProperties
        half.width.preferred = .fractional(0.5)
        split.setViewProperties(half, for: .primary)
        split.setViewProperties(half, for: .secondary)
        arrangement.updateArrangement(split)
        return arrangement
    }

    func updateUIViewController(_ arrangement: UIArrangementViewController, context: Context) {
        (arrangement.viewController(for: .primary) as? UIHostingController<Primary>)?.rootView = primary
        (arrangement.viewController(for: .secondary) as? UIHostingController<Secondary>)?.rootView = secondary
    }

    private func host<V: View>(_ view: V) -> UIHostingController<V> {
        let host = UIHostingController(rootView: view)
        host.view.backgroundColor = .clear
        return host
    }
}

/// The person button: who is signed in, and signing out.
struct AccountButton: View {
    let account: Account
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            Image(systemName: "person.crop.circle")
        }
        .accessibilityLabel("Account")
        .sheet(isPresented: $showing) { AccountView(account: account) }
    }
}

// MARK: The ring, the button and Turns off at

struct NowColumn: View {
    let store: Store
    let account: Account
    /// A phone turned sideways: no greeting (iOS drops its own large titles there too) and a smaller
    /// ring, so the ring and the button fit the height.
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    private var short: Bool { verticalSizeClass == .compact }

    var body: some View {
        VStack(spacing: short ? 12 : 20) {
            if !short {
                Text(Clock.greeting(hour: Calendar.current.component(.hour, from: .now), name: account.name))
                    .font(.largeTitle.bold())
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button { Task { await store.toggle() } } label: {
                Ring(session: store.session, size: short ? 180 : 260)
            }
            .buttonStyle(.plain)
            .disabled(!canToggle)
            .accessibilityLabel(buttonTitle)

            Button { Task { await store.toggle() } } label: {
                Text(buttonTitle).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!canToggle || store.busy)
            .sensoryFeedback(.impact, trigger: store.session?.state)

            if let until = store.session?.until {
                HStack {
                    Button { Task { await store.moveUntil(minutes: -10) } } label: {
                        Image(systemName: "minus")
                    }
                    .disabled(!store.canMoveEarlier() || store.busy)
                    .accessibilityLabel("10 minutes earlier")
                    Spacer()
                    VStack {
                        Text("Turns off at").font(.subheadline).foregroundStyle(.secondary)
                        Text(Clock.time(until)).font(.title2.bold()).monospacedDigit()
                    }
                    Spacer()
                    Button { Task { await store.moveUntil(minutes: 10) } } label: {
                        Image(systemName: "plus")
                    }
                    .disabled(store.busy)
                    .accessibilityLabel("10 minutes later")
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .padding()
                .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
            }

            if let message = store.message {
                Text(message).font(.callout).foregroundStyle(.red).multilineTextAlignment(.center)
            } else if let refusal = store.refusal {
                Text(refusal).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            } else if !store.live {
                Text(store.session == nil ? "Connecting to the keeper…" : "Reconnecting…")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var canToggle: Bool {
        guard let state = store.session?.state else { return false }
        return state != "unknown"
    }

    private var buttonTitle: String {
        store.session?.state == "off" ? "Make coffee" : "Turn off"
    }
}

struct Ring: View {
    let session: Session?
    var size: CGFloat = 260
    private var small: Bool { size < 260 }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            ZStack {
                Circle().stroke(Color.secondary.opacity(0.2), lineWidth: small ? 14 : 18)
                Circle()
                    .trim(from: 0, to: progress(at: context.date))
                    .stroke(Color.accentColor.opacity(state == "waiting" ? 0.35 : 1),
                            style: StrokeStyle(lineWidth: small ? 14 : 18, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut, value: progress(at: context.date))
                VStack(spacing: 6) {
                    Image(systemName: "cup.and.heat.waves.fill")
                        .font(.system(size: small ? 30 : 40))
                        .foregroundStyle(hot ? Color.accentColor : Color.secondary)
                    Text(title).font(small ? .title2.bold() : .title.bold())
                    Text(caption).font(small ? .footnote : .subheadline).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center).padding(.horizontal, small ? 24 : 36)
                }
            }
            .frame(width: size, height: size)
            .padding(9)
        }
    }

    private var state: String { session?.state ?? "unknown" }
    private var hot: Bool { state == "brewing" || state == "warming" }

    private var title: String {
        switch state {
        case "brewing": "Brewing"
        case "warming": "Warming"
        case "waiting": "Waiting"
        case "off": "Off"
        default: "—"
        }
    }

    private var caption: String {
        switch state {
        case "brewing", "warming": session?.start.map { "On since \(Clock.time($0))" } ?? ""
        case "waiting": "Switch on the machine to brew"
        case "off": session?.next.map { "Next coffee " + nextText($0) } ?? "Tap to make coffee"
        default: session == nil ? "" : "The plug isn't answering"
        }
    }

    private func nextText(_ seconds: Double) -> String {
        let date = Date(timeIntervalSince1970: seconds)
        let day = Calendar.current.isDateInToday(date) ? "" : Calendar.current.isDateInTomorrow(date)
            ? "tomorrow " : date.formatted(.dateTime.weekday(.abbreviated)) + " "
        return day + Clock.time(seconds)
    }

    /// Brewing fills over the first 6 minutes; Warming empties toward Turns off at.
    private func progress(at now: Date) -> Double {
        let t = now.timeIntervalSince1970
        switch state {
        case "brewing":
            guard let start = session?.start else { return 1 }
            return min(1, max(0.05, (t - start) / 360))
        case "warming":
            guard let start = session?.start, let until = session?.until, until > start else { return 1 }
            return min(1, max(0, (until - t) / (until - start)))
        case "waiting": return 1
        default: return 0
        }
    }
}

// MARK: Today, Tomorrow and the usual times

struct DayColumn: View {
    let store: Store
    @State private var editingUsual = false
    @State private var usualStart = Date.now
    @State private var usualEnd = Date.now

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if let day = store.tomorrow {
                Card(title: tomorrowTitle(day)) {
                    Toggle("Coffee \(tomorrowTitle(day).lowercased())", isOn: Binding(
                        get: { day.start != nil },
                        set: { on in Task { await store.setTomorrow(on: on) } }
                    ))
                    if let start = day.start {
                        DatePicker("Starts at", selection: Binding(
                            get: { Date(timeIntervalSince1970: start) },
                            set: { value in Task { await store.setTomorrow(start: value) } }
                        ), displayedComponents: .hourAndMinute)
                        if let end = day.end {
                            DatePicker("Stays warm until", selection: Binding(
                                get: { Date(timeIntervalSince1970: end) },
                                set: { value in Task { await store.setTomorrow(end: value) } }
                            ), displayedComponents: .hourAndMinute)
                        }
                    }
                    if day.changed {
                        Button("Back to the usual") { Task { await store.backToUsual() } }
                    }
                    // The next morning first, the full schedule one tap away (the Health app's
                    // sleep schedule does the same).
                    if let routine = store.routine {
                        Divider()
                        usualRow(routine)
                    }
                }
                .disabled(store.busy)
            }

            // Only before the plan loads: the schedule is otherwise a row in the Tomorrow card.
            if store.tomorrow == nil, let routine = store.routine {
                Card(title: "Usual") { usualRow(routine) }
            }

            TodayCard(items: store.today)
        }
    }

    private func usualRow(_ routine: Routine) -> some View {
        Button {
            usualStart = Clock.date(hhmm: routine.start)
            usualEnd = Clock.date(hhmm: routine.end)
            editingUsual = true
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Usual schedule")
                    Text("Weekdays \(Clock.time(hhmm: routine.start)) – \(Clock.time(hhmm: routine.end))")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $editingUsual) {
            NavigationStack {
                Form {
                    Section {
                        DatePicker("Starts at", selection: $usualStart, displayedComponents: .hourAndMinute)
                        DatePicker("Stays warm until", selection: $usualEnd, displayedComponents: .hourAndMinute)
                    } footer: {
                        Text("Weekdays. Weekends stay off.")
                    }
                }
                .navigationTitle("Usual schedule")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { editingUsual = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            editingUsual = false
                            Task { await store.setRoutine(start: usualStart, end: usualEnd) }
                        }
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    private func tomorrowTitle(_ day: Day) -> String {
        Clock.noon(of: day.date).map(Calendar.current.isDateInToday) == true ? "This morning" : "Tomorrow"
    }
}

/// Today's events, last on the screen and folded to the latest one: history, checked now and then.
/// Newest first, like any activity log, so the folded line stays put when the card opens.
struct TodayCard: View {
    let items: [TodayItem]
    @State private var expanded = false

    var body: some View {
        Card(title: "Today") {
            if let latest = items.last {
                let newestFirst = Array(items.reversed())
                // The time column is as wide as its widest time, at any text size.
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 8) {
                    ForEach(expanded ? newestFirst : [latest], id: \.self) { item in
                        GridRow {
                            Text(Clock.time(item.ts)).monospacedDigit().foregroundStyle(.secondary)
                                .lineLimit(1).fixedSize()
                            Text(item.text).fixedSize(horizontal: false, vertical: true) // wraps; a Grid row would truncate
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                if items.count > 1 {
                    Button(expanded ? "Show less" : "Show all \(items.count)") {
                        withAnimation { expanded.toggle() }
                    }
                }
            } else {
                Text("Nothing yet today").foregroundStyle(.secondary)
            }
        }
    }
}

struct Card<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
    }
}
