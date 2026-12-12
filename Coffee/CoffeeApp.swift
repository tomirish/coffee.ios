import SwiftUI

/// Hands the notification token iOS gives the app to PushTokens.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        MainActor.assumeIsolated { PushTokens.shared.notify(deviceToken) }
    }
}

@main
struct CoffeeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var account = Account.shared
    @State private var store = Store(api: .live)
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Also on a background launch, when the keeper has just started a card: its token
        // arrives then.
        Account.shared.beforeSignOut = { await PushTokens.shared.forget() }
        if Account.shared.signedIn {
            PushTokens.shared.follow()
            Self.nameThisDevice()
            // Also on a background launch for an office exit: the monitor delivers it once watched.
            LeaveWatcher.shared.sync()
        }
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
                if signedIn {
                    PushTokens.shared.follow()
                    Self.nameThisDevice()
                }
            }
        }
    }

    /// Names this sign-in in the person's list of devices. Best effort: a failure is tried again
    /// at the next launch, and naming it twice changes nothing.
    private static func nameThisDevice() {
        Task { try? await SessionsAPI.live.name(DeviceName.current) }
    }

    /// The live view runs while the app is open and someone is signed in.
    private func follow() {
        if scenePhase == .active && account.signedIn { store.start() } else { store.stop() }
    }
}

