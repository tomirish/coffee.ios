import SwiftUI

@main
struct CoffeeApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var account = Account.shared
    @State private var store = Store(api: .live)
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

final class AppDelegate: NSObject, UIApplicationDelegate {
    /// A phone-sized screen stays upright, as phone apps like this one do; the Duo opened, a
    /// small tablet, turns either way.
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        guard let screen = window?.windowScene?.screen else { return .portrait }
        return min(screen.bounds.width, screen.bounds.height) < 500 ? .portrait : .all
    }
}
