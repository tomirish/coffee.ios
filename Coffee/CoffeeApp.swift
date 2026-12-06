import SwiftUI

@main
struct CoffeeApp: App {
    /// The keeper, reached over Tailscale for now (Cloudflare and sign-in come later).
    @State private var store = Store(api: CoffeeAPI(base: URL(string: "https://coffee.tomirish.net/")!))
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
                .onChange(of: scenePhase, initial: true) { _, phase in
                    if phase == .active { store.start() } else if phase == .background { store.stop() }
                }
        }
    }
}
