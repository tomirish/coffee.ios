import Foundation
import Testing
@testable import Coffee

/// Answers each request with the next reply in line, and remembers what it was sent.
final class Stub: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var replies: [(Int, String)] = []
    nonisolated(unsafe) static var seen: [URLRequest] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        Stub.seen.append(request)
        let (code, body) = Stub.replies.removeFirst()
        let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    static func session(_ replies: [(Int, String)]) -> URLSession {
        Stub.replies = replies
        Stub.seen = []
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Stub.self]
        return URLSession(configuration: config)
    }
}

actor FakeTokens: TokenSource {
    private(set) var refreshes = 0
    private(set) var wasSignedOut = false
    func token() async throws -> String { "old" }
    func refreshed() async throws -> String {
        refreshes += 1
        return "fresh"
    }
    func signedOut() async { wasSignedOut = true }
}

@Suite(.serialized) struct SigningIn {
    let base = URL(string: "https://coffee-api.example/")!

    @Test func everyRequestCarriesTheSignIn() async throws {
        let tokens = FakeTokens()
        let api = CoffeeAPI(base: base, urlSession: Stub.session([(200, #"{"start": "04:45", "end": "08:30"}"#)]), tokens: tokens)
        _ = try await api.get("routine", as: Routine.self)
        #expect(Stub.seen.first?.value(forHTTPHeaderField: "Authorization") == "Bearer old")
    }

    @Test func aRetryAfterRefreshSucceeds() async throws {
        let tokens = FakeTokens()
        let api = CoffeeAPI(base: base, urlSession: Stub.session([(401, #"{"error": "sign in"}"#), (200, #"{"start": "04:45", "end": "08:30"}"#)]), tokens: tokens)
        let routine = try await api.get("routine", as: Routine.self)
        #expect(routine == Routine(start: "04:45", end: "08:30"))
        #expect(await tokens.refreshes == 1)
        #expect(await !tokens.wasSignedOut)
        #expect(Stub.seen.last?.value(forHTTPHeaderField: "Authorization") == "Bearer fresh")
    }

    @Test func aRejectedRequestRefreshesOnceThenSignsOut() async {
        let tokens = FakeTokens()
        let api = CoffeeAPI(base: base, urlSession: Stub.session([(401, #"{"error": "sign in"}"#), (401, #"{"error": "sign in"}"#)]), tokens: tokens)
        await #expect(throws: APIError.signedOut) { try await api.send("POST", "session") }
        #expect(await tokens.refreshes == 1)
        #expect(await tokens.wasSignedOut)
    }

    @Test func anAccountWithoutCoffeeSaysSoAndStaysSignedIn() async {
        // Right after sign-up the account has no apps yet; once ISAC adds coffee, a refresh picks it up.
        let tokens = FakeTokens()
        let refusal = #"{"error": "This Apple account can't use Coffee"}"#
        let api = CoffeeAPI(base: base, urlSession: Stub.session([(403, refusal), (403, refusal)]), tokens: tokens)
        await #expect(throws: APIError(message: "This Apple account can't use Coffee")) { try await api.send("POST", "session") }
        #expect(await tokens.refreshes == 1)
        #expect(await !tokens.wasSignedOut)
    }
}

actor OfflineTokens: TokenSource {
    private(set) var wasSignedOut = false
    func token() async throws -> String { throw URLError(.notConnectedToInternet) }
    func refreshed() async throws -> String { throw URLError(.notConnectedToInternet) }
    func signedOut() async { wasSignedOut = true }
}

@Test func beingOfflineNeverSignsAnyoneOut() async {
    // The session needed renewing while the phone had no connection: an error, not a sign-out.
    let tokens = OfflineTokens()
    let api = CoffeeAPI(base: URL(string: "https://coffee-api.example/")!, urlSession: Stub.session([]), tokens: tokens)
    await #expect(throws: URLError.self) { try await api.send("POST", "session") }
    #expect(await !tokens.wasSignedOut)
}

actor RefusedTokens: TokenSource {
    private(set) var wasSignedOut = false
    func token() async throws -> String { throw APIError.signedOut }
    func refreshed() async throws -> String { throw APIError.signedOut }
    func signedOut() async { wasSignedOut = true }
}

@Test func aSignInTheAccountsRefuseSignsOut() async {
    let tokens = RefusedTokens()
    let api = CoffeeAPI(base: URL(string: "https://coffee-api.example/")!, urlSession: Stub.session([]), tokens: tokens)
    await #expect(throws: APIError.signedOut) { try await api.send("POST", "session") }
    #expect(await tokens.wasSignedOut)
}

@Test(arguments: [(7, "Julie", "Good morning, Julie"), (19, "Tom", "Good evening, Tom"), (7, nil, "Good morning")])
func theGreetingUsesTheName(hour: Int, name: String?, expected: String) {
    #expect(Clock.greeting(hour: hour, name: name) == expected)
}

@Test func theNonceAppleSeesIsTheHashOfTheOneSupabaseChecks() {
    #expect(Nonce.sha256("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    let raw = Nonce.make()
    #expect(raw.count >= 32 && raw != Nonce.make())
}
