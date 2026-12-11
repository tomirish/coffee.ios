import SwiftUI

/// Who is signed in, and signing out: of this iPhone, or everywhere (for a lost phone).
struct AccountView: View {
    let account: Account
    @Environment(\.dismiss) private var dismiss
    @State private var offices = PlaceStore.shared.offices
    @State private var hasHome = PlaceStore.shared.home != nil
    @State private var finding = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(account.name.map { "Signed in as \($0)" } ?? "Signed in")
                }
                Section {
                    Button("This is an office") { mark { PlaceStore.shared.offices.append($0) } }
                    if !offices.isEmpty {
                        ForEach(offices.indices, id: \.self) { n in Text("Office \(n + 1)") }
                            .onDelete { rows in
                                PlaceStore.shared.offices.remove(atOffsets: rows)
                                offices = PlaceStore.shared.offices
                                LeaveWatcher.shared.sync()
                            }
                    }
                    Button(hasHome ? "Home is set: move it here" : "This is home") {
                        mark { PlaceStore.shared.home = $0 }
                    }
                } header: {
                    Text("Leaving the office")
                } footer: {
                    Text("Leaving an office starts a 2-minute countdown, then tells Julie when you'll be home. "
                         + "Your offices and home stay on this phone.")
                }
                .disabled(finding)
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
        }
    }

    /// Saves where the phone is now, then watches the offices again.
    private func mark(_ save: @escaping (Place) -> Void) {
        finding = true
        Task {
            if let here = await LeaveWatcher.here() { save(here) }
            offices = PlaceStore.shared.offices
            hasHome = PlaceStore.shared.home != nil
            finding = false
            LeaveWatcher.shared.sync()
        }
    }
}
