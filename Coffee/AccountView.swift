import SwiftUI

/// Who is signed in, and signing out: of this iPhone, or everywhere (for a lost phone).
struct AccountView: View {
    let account: Account
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(account.name.map { "Signed in as \($0)" } ?? "Signed in")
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
        }
    }
}
