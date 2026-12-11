import SwiftUI

@main
struct CoffeeApp: App {
    @State private var account = Account.shared
    @State private var store = Store(api: .live)
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Also on a background launch, when the keeper has just started a card: its token
        // arrives then.
        Account.shared.beforeSignOut = { await PushTokens.shared.forget() }
        if Account.shared.signedIn { PushTokens.shared.follow() }
    }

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
            .onChange(of: account.signedIn) { _, signedIn in
                follow()
                if signedIn { PushTokens.shared.follow() }
            }
        }
    }

    /// The live view runs while the app is open and someone is signed in.
    private func follow() {
        if scenePhase == .active && account.signedIn { store.start() } else { store.stop() }
    }
}

