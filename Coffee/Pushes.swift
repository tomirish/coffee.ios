import ActivityKit
import CoreLocation
import Foundation
import UIKit
import UserNotifications

/// Every push token this phone has: the pot card's start and own token, the leaving card's start
/// and own token, and the notification token. Missing ones are not sent.
struct PushTokenSet: Equatable {
    var start: Data
    var activity: Data?
    var leavingStart: Data?
    var leaving: Data?
    var notify: Data?
}

/// The phone's push tokens, kept by the keeper under whoever is signed in (dev.tools
/// apps/coffee: PUT /api/v1/devices/{id}). A start token lets the keeper start a card (a pot, or
/// leaving the office); a running card's own token lets it update and end that card; the
/// notification token gets the leaving message and the Coffee is ready notification. The choice
/// and away say which of the pot's pushes this phone gets.
enum Pushes {
    /// Tried again after each wait, then the error: a registration lost on a home crossing (often
    /// mid-switch from cellular to Wi-Fi) would leave the keeper with a stale away.
    static func register(device: String, tokens: PushTokenSet, delivery: Delivery, _ api: CoffeeAPI,
                         waits: [Duration] = [.seconds(5), .seconds(30)]) async throws {
        struct Body: Encodable {
            var startToken: String
            var activityToken, leavingStartToken, leavingToken, notifyToken: String?
            var choice: String
            var away: Bool
            enum CodingKeys: String, CodingKey {
                case startToken = "start_token"
                case activityToken = "activity_token"
                case leavingStartToken = "leaving_start_token"
                case leavingToken = "leaving_token"
                case notifyToken = "notify_token"
                case choice, away
            }
        }
        let body = Body(startToken: hex(tokens.start), activityToken: tokens.activity.map(hex),
                        leavingStartToken: tokens.leavingStart.map(hex), leavingToken: tokens.leaving.map(hex),
                        notifyToken: tokens.notify.map(hex), choice: delivery.choice.rawValue, away: delivery.away)
        for wait in waits {
            do {
                return try await api.send("PUT", "devices/" + device, body: body)
            } catch {
                try await Task.sleep(for: wait)
            }
        }
        try await api.send("PUT", "devices/" + device, body: body)
    }

    /// The tokens to register: no notification token while notifications are off in Settings, so
    /// the keeper counts a missed greeting rather than Apple dropping it quietly.
    static func allowing(_ tokens: PushTokenSet, notifications: Bool) -> PushTokenSet {
        var tokens = tokens
        if !notifications { tokens.notify = nil }
        return tokens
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
/// when the card's own token arrives. Also asks, once, for notifications (the leaving message).
@MainActor final class PushTokens {
    static let shared = PushTokens()

    private var tokens: PushTokenSet?
    private var pending = PushTokenSet(start: Data())
    private var sent: Delivery?
    private var delivery = Delivery(choice: .activity, away: false)
    private var notificationsAllowed = true
    private var tasks: [Task<Void, Never>] = []
    private let api = CoffeeAPI.live

    private var device: String? { UIDevice.current.identifierForVendor?.uuidString }

    func follow() {
        guard tasks.isEmpty else { return }
        delivery = ReadyStore.shared.delivery(
            home: PlaceStore.shared.home, always: CLLocationManager().authorizationStatus == .authorizedAlways)
        tasks.append(Task {
            for await token in Activity<CoffeeActivityAttributes>.pushToStartTokenUpdates {
                pending.start = token
                await send()
            }
        })
        tasks.append(Task {
            for await token in Activity<LeavingActivityAttributes>.pushToStartTokenUpdates {
                pending.leavingStart = token
                await send()
            }
        })
        tasks.append(Task {
            for await card in Activity<CoffeeActivityAttributes>.activityUpdates { watch(card) }
        })
        tasks.append(Task {
            for await card in Activity<LeavingActivityAttributes>.activityUpdates { watch(card) }
        })
        for card in Activity<CoffeeActivityAttributes>.activities { watch(card) }
        for card in Activity<LeavingActivityAttributes>.activities { watch(card) }
        tasks.append(Task {
            let center = UNUserNotificationCenter.current()
            let allowed = (try? await center.requestAuthorization(options: [.alert])) == true
            await checkNotifications()
            if allowed { UIApplication.shared.registerForRemoteNotifications() }
        })
    }

    /// Whether notifications are off in Settings now; re-registers when that changed. Also run
    /// each time Coffee comes to the front.
    func checkNotifications() async {
        notificationsAllowed = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus != .denied
        await send()
    }

    /// The notification token, from the app delegate.
    func notify(_ token: Data) {
        pending.notify = token
        Task { await send() }
    }

    /// The choice or away changed: register again. Leaving the Live Activity ends the pot card on
    /// this phone at once and stops sending its token.
    func deliver(_ delivery: Delivery) {
        self.delivery = delivery
        if delivery.choice != .activity {
            pending.activity = nil
            Task {
                for card in Activity<CoffeeActivityAttributes>.activities {
                    await card.end(nil, dismissalPolicy: .immediate)
                }
            }
        }
        Task { await send() }
    }

    /// Before signing out, while the sign-in still works: no more cards or messages for this phone.
    func forget() async {
        tasks.forEach { $0.cancel() }
        tasks = []
        pending = PushTokenSet(start: Data())
        tokens = nil
        sent = nil
        for card in Activity<CoffeeActivityAttributes>.activities {
            await card.end(nil, dismissalPolicy: .immediate)
        }
        for card in Activity<LeavingActivityAttributes>.activities {
            await card.end(nil, dismissalPolicy: .immediate)
        }
        UIApplication.shared.unregisterForRemoteNotifications()
        if let device { try? await Pushes.forget(device: device, api) }
    }

    private func watch(_ card: Activity<CoffeeActivityAttributes>) {
        tasks.append(Task {
            for await token in card.pushTokenUpdates where delivery.choice == .activity {
                pending.activity = token
                await send()
            }
        })
    }

    private func watch(_ card: Activity<LeavingActivityAttributes>) {
        tasks.append(Task {
            for await token in card.pushTokenUpdates {
                pending.leaving = token
                await send()
            }
        })
    }

    /// Registers once the pot card's start token is known (the keeper needs it), and again on
    /// every change of a token, the choice or away.
    private func send() async {
        let registering = Pushes.allowing(pending, notifications: notificationsAllowed)
        guard !registering.start.isEmpty, registering != tokens || delivery != sent, let device else { return }
        tokens = registering
        sent = delivery
        // A home crossing wakes Coffee only briefly: ask for the time the retries need.
        let background = UIApplication.shared.beginBackgroundTask(withName: "register")
        defer { UIApplication.shared.endBackgroundTask(background) }
        do {
            try await Pushes.register(device: device, tokens: registering, delivery: delivery, api)
        } catch {
            tokens = nil  // try again on the next change
            sent = nil
        }
    }
}
