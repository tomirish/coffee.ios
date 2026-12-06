import SwiftUI

@main
struct CoffeeApp: App {
    @State private var account = Account.shared
    /// The keeper, through the coffee Worker, which checks the sign-in (dev.tools apps/coffee/worker).
    @State private var store = Store(api: CoffeeAPI(base: URL(string: "https://coffee-api.tomirish.net/")!, tokens: Account.shared))
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                if account.signedIn {
                    ContentView(store: store, account: account)
                } else {
                    SignInView(account: account)
                }
            }
            .onChange(of: scenePhase, initial: true) { _, _ in follow() }
            .onChange(of: account.signedIn) { _, _ in follow() }
        }
    }

    /// The live view runs while the app is open and someone is signed in.
    private func follow() {
        if scenePhase == .active && account.signedIn { store.start() } else { store.stop() }
    }
}
