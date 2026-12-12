import CoreLocation
import SwiftUI
import UserNotifications

/// Who is signed in, how Coffee's ready reaches this phone, the places, and signing out: this
/// iPhone, or any of the person's other devices.
struct AccountView: View {
    let account: Account
    var sessions = SessionsAPI.live
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var offices = PlaceStore.shared.offices
    @State private var home = PlaceStore.shared.home
    @State private var choice = ReadyStore.shared.choice
    @State private var homeOnly = ReadyStore.shared.homeOnly
    @State private var always = false
    @State private var notificationsAllowed = true
    @State private var editing: Editing?
    @State private var others: Others = .loading
    @State private var ending: SignedInDevice?
    @State private var endingAll = false

    /// The person's other sign-ins, as last loaded.
    private enum Others {
        case loading, failed
        case loaded([SignedInDevice])
    }

    /// Which place the Location screen is setting.
    private enum Editing: Identifiable {
        case office(Int?), home
        var id: String {
            switch self {
            case .office(let n): "office-\(n.map(String.init) ?? "new")"
            case .home: "home"
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(account.name.map { "Signed in as \($0)" } ?? "Signed in")
                }
                Section {
                    Picker("When coffee is ready", selection: $choice) {
                        ForEach(ReadyChoice.allCases, id: \.self) { Text($0.label) }
                    }
                    .pickerStyle(.menu)
                    if choice != .off {
                        Toggle("Only when I'm home", isOn: $homeOnly)
                    }
                    Button { editing = .home } label: {
                        Label(home.map { label($0, or: "Home") } ?? "Set home", systemImage: "house.fill")
                    }
                } header: {
                    Text("Coffee's ready")
                } footer: {
                    if let note = ReadyText.footer(choice: choice, homeOnly: homeOnly, homeSet: home != nil,
                                                   always: always, notificationsAllowed: notificationsAllowed) {
                        Text(note)
                    }
                }
                Section {
                    ForEach(offices.indices, id: \.self) { n in
                        Button { editing = .office(n) } label: {
                            Label(label(offices[n], or: "Office \(n + 1)"), systemImage: "briefcase.fill")
                        }
                    }
                    .onDelete { rows in
                        PlaceStore.shared.offices.remove(atOffsets: rows)
                        changed()
                    }
                    Button("Add an office", systemImage: "plus") { editing = .office(nil) }
                } header: {
                    Text("Leaving the office")
                } footer: {
                    Text("Leaving an office starts a 2-minute countdown, then tells Julie when you'll be home. "
                         + "Home is set above. Your offices and home stay on this phone.")
                }
                Section {
                    HStack {
                        Text("This iPhone")
                        Spacer()
                        Button("Sign out", role: .destructive) {
                            Task { await account.signOut() }
                        }
                        .buttonStyle(.borderless)
                    }
                }
                Section {
                    switch others {
                    case .loading:
                        ProgressView()
                    case .failed:
                        Text("Couldn't load your devices").foregroundStyle(.secondary)
                    case .loaded(let devices) where devices.isEmpty:
                        Text("No other devices").foregroundStyle(.secondary)
                    case .loaded(let devices):
                        ForEach(devices) { device in
                            HStack {
                                VStack(alignment: .leading) {
                                    // Text a device sent: shown as it is, never read as markdown.
                                    Text(verbatim: device.label)
                                    Text(verbatim: device.lastUsedText(now: .now, calendar: .current))
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Sign out", role: .destructive) { ending = device }
                                    .buttonStyle(.borderless)
                            }
                        }
                        Button("Sign out of all other devices", role: .destructive) { endingAll = true }
                    }
                } header: {
                    Text("Other devices")
                } footer: {
                    Text("A device you sign out stops working within the hour.")
                }
            }
            .task { await loadOthers() }
            .refreshable { await loadOthers() }
            .confirmationDialog(
                ending.map { "Sign out \($0.label)?" } ?? "",
                isPresented: Binding(get: { ending != nil }, set: { if !$0 { ending = nil } }),
                titleVisibility: .visible,
                presenting: ending
            ) { device in
                Button("Sign out", role: .destructive) {
                    Task {
                        try? await sessions.end(device.id)
                        await loadOthers()
                    }
                }
            }
            .confirmationDialog("Sign out of all other devices?", isPresented: $endingAll, titleVisibility: .visible) {
                Button("Sign out", role: .destructive) {
                    Task {
                        try? await sessions.endOthers()
                        await loadOthers()
                    }
                }
            }
            .onChange(of: choice) { _, choice in
                ReadyStore.shared.choice = choice
                if choice == .notify { Task { await askForNotifications() } }
                PlaceWatcher.shared.sync()
            }
            .onChange(of: homeOnly) { _, homeOnly in
                ReadyStore.shared.homeOnly = homeOnly
                PlaceWatcher.shared.sync()
            }
            // Back from Settings: show what is allowed now.
            .task(id: scenePhase) { await refresh() }
            .navigationTitle("Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .sheet(item: $editing) { editing in
                switch editing {
                case .office(let n):
                    PlacePicker(title: "Office", place: n.map { offices[$0] }) { place in
                        if let n { PlaceStore.shared.offices[n] = place } else { PlaceStore.shared.offices.append(place) }
                        changed()
                    }
                case .home:
                    PlacePicker(title: "Home", place: home) { place in
                        PlaceStore.shared.home = place
                        changed()
                    }
                }
            }
        }
    }

    private func label(_ place: Place, or fallback: String) -> String {
        place.name.isEmpty ? fallback : place.name
    }

    /// Whether location is Always and notifications are not turned off, for the footer.
    private func refresh() async {
        always = CLLocationManager().authorizationStatus == .authorizedAlways
        notificationsAllowed = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus != .denied
    }

    /// PushTokens asks once at launch; this covers choosing Notification later.
    private func askForNotifications() async {
        let center = UNUserNotificationCenter.current()
        if await center.notificationSettings().authorizationStatus == .notDetermined,
           (try? await center.requestAuthorization(options: [.alert])) == true {
            UIApplication.shared.registerForRemoteNotifications()
        }
        await refresh()
    }

    /// Lists the other devices again. A device already gone simply isn't in the list.
    private func loadOthers() async {
        do {
            others = .loaded(try await sessions.list().filter { !$0.thisDevice })
        } catch {
            others = .failed
        }
    }

    /// Shows the saved places, then watches the places again.
    private func changed() {
        offices = PlaceStore.shared.offices
        home = PlaceStore.shared.home
        PlaceWatcher.shared.sync()
    }
}
