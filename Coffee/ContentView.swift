import SwiftUI

struct ContentView: View {
    let store: Store
    let account: Account
    /// Space between each column and the fold.
    private let foldGap: CGFloat = 24

    var body: some View {
        // The account button lives in the toolbar, where iOS places and sizes it on every phone.
        NavigationStack {
        GeometryReader { geometry in
            let insets = geometry.safeAreaInsets
            ScrollView {
                if geometry.size.width >= 640 {
                    // The Duo opened wide: the ring on the left half, the day on the right. The
                    // fold is the middle of the whole screen, not of the safe area: the status bar
                    // runs down the right edge and would pull a safe-area middle off the fold.
                    let fold = (geometry.size.width + insets.leading + insets.trailing) / 2 - insets.leading
                    HStack(alignment: .top, spacing: foldGap * 2) {
                        NowColumn(store: store, account: account)
                            .frame(width: fold - foldGap - 24)
                        DayColumn(store: store)
                            .frame(width: geometry.size.width - fold - foldGap - 24)
                    }
                    .padding(.vertical, 24)
                    .padding(.leading, 24)
                } else {
                    VStack(spacing: 28) {
                        NowColumn(store: store, account: account)
                        DayColumn(store: store)
                    }
                    .padding(20)
                }
            }
        }
        .background(Color(.systemGroupedBackground))
        .refreshable { await store.refresh() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { AccountButton(account: account) }
        }
        }
        .tint(.accentColor)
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

    var body: some View {
        VStack(spacing: 20) {
            Text(Clock.greeting(hour: Calendar.current.component(.hour, from: .now), name: account.name))
                .font(.largeTitle.bold())
                .frame(maxWidth: .infinity, alignment: .leading)

            Button { Task { await store.toggle() } } label: {
                Ring(session: store.session)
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

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            ZStack {
                Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 18)
                Circle()
                    .trim(from: 0, to: progress(at: context.date))
                    .stroke(Color.accentColor.opacity(state == "waiting" ? 0.35 : 1),
                            style: StrokeStyle(lineWidth: 18, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut, value: progress(at: context.date))
                VStack(spacing: 6) {
                    Image(systemName: "cup.and.heat.waves.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(hot ? Color.accentColor : Color.secondary)
                    Text(title).font(.title.bold())
                    Text(caption).font(.subheadline).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center).padding(.horizontal, 36)
                }
            }
            .frame(width: 260, height: 260)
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
            Card(title: "Today") {
                if store.today.isEmpty {
                    Text("Nothing yet today").foregroundStyle(.secondary)
                } else {
                    // The time column is as wide as its widest time, at any text size.
                    Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 8) {
                        ForEach(store.today, id: \.self) { item in
                            GridRow {
                                Text(Clock.time(item.ts)).monospacedDigit().foregroundStyle(.secondary)
                                    .lineLimit(1).fixedSize()
                                Text(item.text).fixedSize(horizontal: false, vertical: true) // wraps; a Grid row would truncate
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
            }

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
                }
                .disabled(store.busy)
            }

            if let routine = store.routine {
                Card(title: "Usual") {
                    if editingUsual {
                        DatePicker("Weekdays from", selection: $usualStart, displayedComponents: .hourAndMinute)
                        DatePicker("Until", selection: $usualEnd, displayedComponents: .hourAndMinute)
                        Button("Done") {
                            editingUsual = false
                            Task { await store.setRoutine(start: usualStart, end: usualEnd) }
                        }
                        .buttonStyle(.borderedProminent)
                    } else {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Weekdays \(Clock.time(hhmm: routine.start)) – \(Clock.time(hhmm: routine.end))")
                                Text("Weekends off").foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Edit") {
                                usualStart = Clock.date(hhmm: routine.start)
                                usualEnd = Clock.date(hhmm: routine.end)
                                editingUsual = true
                            }
                        }
                    }
                }
            }
        }
    }

    private func tomorrowTitle(_ day: Day) -> String {
        Clock.noon(of: day.date).map(Calendar.current.isDateInToday) == true ? "This morning" : "Tomorrow"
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
