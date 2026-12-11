import SwiftUI

/// Who is signed in, and signing out: of this iPhone, or everywhere (for a lost phone).
struct AccountView: View {
    let account: Account
    @Environment(\.dismiss) private var dismiss
    @State private var offices = PlaceStore.shared.offices
    @State private var home = PlaceStore.shared.home
    @State private var editing: Editing?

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
                    Button { editing = .home } label: {
                        Label(home.map { label($0, or: "Home") } ?? "Set home", systemImage: "house.fill")
                    }
                } header: {
                    Text("Leaving the office")
                } footer: {
                    Text("Leaving an office starts a 2-minute countdown, then tells Julie when you'll be home. "
                         + "Your offices and home stay on this phone.")
                }
                Section {
                    Button("Sign out of this iPhone", role: .destructive) {
                        Task { await account.signOut(everywhere: false) }
                    }
                    Button("Sign out everywhere", role: .destructive) {
                        Task { await account.signOut(everywhere: true) }
                    }
                } footer: {
                    Text("Everywhere signs you out on every device, for a lost phone.")
                }
            }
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

    /// Shows the saved places, then watches the offices again.
    private func changed() {
        offices = PlaceStore.shared.offices
        home = PlaceStore.shared.home
        LeaveWatcher.shared.sync()
    }
}
