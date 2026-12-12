import Auth
import CryptoKit
import Foundation
import Observation
import Security
import WidgetKit

/// The family's accounts: Supabase project tomirish-net, Sign in with Apple only. Which apps a
/// person may use is in their account (app_metadata.apps), set by ISAC, checked by the coffee Worker.
enum Accounts {
    static let url = URL(string: "https://whjtqpfesffwyrxvupbo.supabase.co/auth/v1")!
    /// The accounts' own functions (coffee.ios supabase/migrations), as PostgREST serves them.
    static let rest = URL(string: "https://whjtqpfesffwyrxvupbo.supabase.co/rest/v1/")!
    /// Publishable by design: it opens nothing without a sign-in.
    static let key = "sb_publishable_Ey-OQjc8iM8jLnlBoUSlFg_eVxeV9yj"
}

/// Sign-ins for the keeper's requests. The API asks for a fresh one once when refused. Both
/// throw `APIError.signedOut` only when the accounts refused the sign-in itself; any other
/// error (no connection) is temporary and signs nobody out.
protocol TokenSource: Sendable {
    func token() async throws -> String
    func refreshed() async throws -> String
    func signedOut() async
}

/// Who is signed in on this phone. One client for the whole app, screens and Siri alike, so two
/// refreshes never race (Supabase ends a session when a refresh token is used twice).
@MainActor @Observable
final class Account: TokenSource {
    static let shared = Account()

    private(set) var signedIn: Bool
    private(set) var name: String?
    private let client: AuthClient
    private let snapshots: SnapshotStore
    /// Runs first on a sign-out, while the sign-in still works (the app forgets its Live Activity
    /// tokens at the keeper).
    @ObservationIgnored var beforeSignOut: (@MainActor () async -> Void)?

    init(snapshots: SnapshotStore = .shared) {
        self.snapshots = snapshots
        client = AuthClient(url: Accounts.url, headers: ["apikey": Accounts.key], localStorage: DeviceKeychain(), logger: nil)
        let session = client.currentSession
        signedIn = session != nil
        name = Self.name(of: session)
        let events = client.authStateChanges
        Task { [weak self] in
            for await (_, session) in events {
                self?.signedIn = session != nil
                self?.name = Self.name(of: session)
                // Signed out here or anywhere else (another phone's "sign out everywhere").
                if session == nil { self?.forgetWidget() }
            }
        }
    }

    private static func name(of session: Auth.Session?) -> String? {
        guard case let .string(name)? = session?.user.appMetadata["name"] else { return nil }
        return name
    }

    func token() async throws -> String {
        try await refusedMeansSignedOut { try await client.session.accessToken }
    }

    func refreshed() async throws -> String {
        try await refusedMeansSignedOut { try await client.refreshSession().accessToken }
    }

    /// No session, or the accounts refused it (revoked, signed out everywhere): signed out.
    /// Anything else, a network failure above all, is passed on as it is.
    private func refusedMeansSignedOut(_ get: () async throws -> String) async throws -> String {
        do {
            return try await get()
        } catch AuthError.sessionMissing {
            throw APIError.signedOut
        } catch let AuthError.api(_, _, _, response) where Self.refuses(response.statusCode) {
            throw APIError.signedOut
        }
    }

    /// A 4xx is a refusal of the session, except 408 and 429: a timeout or "too many requests"
    /// says to try later, and must never sign anyone out (sign-in review, 2026-12-06).
    nonisolated static func refuses(_ status: Int) -> Bool {
        (400..<500).contains(status) && ![408, 429].contains(status)
    }

    func signedOut() async { await signOut(everywhere: false) }

    func signInWithApple(idToken: String, nonce: String) async throws {
        _ = try await client.signInWithIdToken(credentials: .init(provider: .apple, idToken: idToken, nonce: nonce))
    }

    /// Everywhere: every device this person is signed in on, for a lost phone.
    func signOut(everywhere: Bool) async {
        await beforeSignOut?()
        try? await client.signOut(scope: everywhere ? .global : .local)
        signedIn = false
        name = nil
        forgetWidget()
    }

    /// The widget shows nothing of a signed-out phone.
    private func forgetWidget() {
        snapshots.clear()
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// Apple signs a hash of the nonce; Supabase checks the token against the nonce itself.
enum Nonce {
    static func make() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func sha256(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// The session in the Keychain: this phone only (never in a backup or another device), readable
/// after the first unlock so Siri can use it with the phone locked.
struct DeviceKeychain: AuthLocalStorage {
    private let service = "net.tomirish.coffee.auth"

    private func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key]
    }

    func store(key: String, value: Data) throws {
        try remove(key: key)
        var item = query(key)
        item[kSecValueData as String] = value
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    func retrieve(key: String) throws -> Data? {
        var item = query(key)
        item[kSecReturnData as String] = true
        item[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(item as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
        return result as? Data
    }

    func remove(key: String) throws {
        let status = SecItemDelete(query(key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }
}

struct KeychainError: Error {
    let status: OSStatus
}
