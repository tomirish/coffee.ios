import ActivityKit
import Foundation
import UIKit

/// The phone's Live Activity tokens, kept by the keeper under whoever is signed in (dev.tools
/// apps/coffee: PUT /api/v1/devices/{id}). The start token lets the keeper start a card on a pot;
/// a running card's own token lets it update and end that card.
enum Pushes {
    static func register(device: String, start: Data, activity: Data?, _ api: CoffeeAPI) async throws {
        struct Tokens: Encodable {
            var startToken: String
            var activityToken: String?
            enum CodingKeys: String, CodingKey {
                case startToken = "start_token"
                case activityToken = "activity_token"
            }
        }
        try await api.send("PUT", "devices/" + device, body: Tokens(startToken: hex(start), activityToken: activity.map(hex)))
    }

    static func forget(device: String, _ api: CoffeeAPI) async throws {
        try await api.send("DELETE", "devices/" + device)
    }

    static func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }
}

/// Follows the tokens iOS hands out and registers each new one. Started at launch while signed
/// in: iOS also launches the app in the background when the keeper starts a card, and that is
/// when the card's own token arrives.
@MainActor final class PushTokens {
    static let shared = PushTokens()

    private var start: Data?
    private var activity: Data?
    private var tasks: [Task<Void, Never>] = []
    private let api = CoffeeAPI.live

    private var device: String? { UIDevice.current.identifierForVendor?.uuidString }

    func follow() {
        guard tasks.isEmpty else { return }
        tasks.append(Task {
            for await token in Activity<CoffeeActivityAttributes>.pushToStartTokenUpdates {
                start = token
                await send()
            }
        })
        tasks.append(Task {
            for await card in Activity<CoffeeActivityAttributes>.activityUpdates { watch(card) }
        })
        for card in Activity<CoffeeActivityAttributes>.activities { watch(card) }
    }

    /// Before signing out, while the sign-in still works: no more cards for this phone.
    func forget() async {
        tasks.forEach { $0.cancel() }
        tasks = []
        start = nil
        activity = nil
        for card in Activity<CoffeeActivityAttributes>.activities {
            await card.end(nil, dismissalPolicy: .immediate)
        }
        if let device { try? await Pushes.forget(device: device, api) }
    }

    private func watch(_ card: Activity<CoffeeActivityAttributes>) {
        tasks.append(Task {
            for await token in card.pushTokenUpdates {
                activity = token
                await send()
            }
        })
    }

    private func send() async {
        guard let start, let device else { return }
        try? await Pushes.register(device: device, start: start, activity: activity, api)
    }
}
