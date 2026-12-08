import Foundation
import Testing
@testable import Coffee

/// Answers each request with the next reply in line for its host, and remembers what it was
/// sent. Each test gets its own host, so suites running side by side never share replies.
final class Stub: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) private static var replies: [String: [(Int, String)]] = [:]
    nonisolated(unsafe) private static var sent: [String: [URLRequest]] = [:]
    private static let lock = NSLock()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let host = request.url!.host()!
        var request = request
        if let stream = request.httpBodyStream {
            request.httpBody = Data(reading: stream)
        }
        let (code, body) = Stub.lock.withLock {
            Stub.sent[host, default: []].append(request)
            return Stub.replies[host]!.removeFirst()
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    /// A session and a base URL whose requests get these replies, in order.
    static func make(_ replies: [(Int, String)]) -> (URLSession, URL) {
        let host = "\(UUID().uuidString.lowercased()).example"
        lock.withLock { Stub.replies[host] = replies }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Stub.self]
        return (URLSession(configuration: config), URL(string: "https://\(host)/")!)
    }

    static func seen(_ base: URL) -> [URLRequest] {
        lock.withLock { sent[base.host()!] ?? [] }
    }
}

extension Data {
    init(reading stream: InputStream) {
        self.init()
        stream.open()
        defer { stream.close() }
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let n = stream.read(&buffer, maxLength: buffer.count)
            guard n > 0 else { break }
            append(buffer, count: n)
        }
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

@Test(arguments: [(400, true), (401, true), (403, true), (408, false), (429, false), (500, false), (200, false)])
func onlyARealRefusalSignsOut(status: Int, signsOut: Bool) {
    #expect(Account.refuses(status) == signsOut)
}

@Suite struct SigningIn {
    @Test func everyRequestCarriesTheSignIn() async throws {
        let tokens = FakeTokens()
        let (session, base) = Stub.make([(200, #"{"start": "04:45", "end": "08:30"}"#)])
        let api = CoffeeAPI(base: base, urlSession: session, tokens: tokens)
        _ = try await api.get("routine", as: Routine.self)
        #expect(Stub.seen(base).first?.value(forHTTPHeaderField: "Authorization") == "Bearer old")
    }

    @Test func aRetryAfterRefreshSucceeds() async throws {
        let tokens = FakeTokens()
        let (session, base) = Stub.make([(401, #"{"error": "sign in"}"#), (200, #"{"start": "04:45", "end": "08:30"}"#)])
        let api = CoffeeAPI(base: base, urlSession: session, tokens: tokens)
        let routine = try await api.get("routine", as: Routine.self)
        #expect(routine == Routine(start: "04:45", end: "08:30"))
        #expect(await tokens.refreshes == 1)
        #expect(await !tokens.wasSignedOut)
        #expect(Stub.seen(base).last?.value(forHTTPHeaderField: "Authorization") == "Bearer fresh")
    }

    @Test func aRejectedRequestRefreshesOnceThenSignsOut() async {
        let tokens = FakeTokens()
        let (session, base) = Stub.make([(401, #"{"error": "sign in"}"#), (401, #"{"error": "sign in"}"#)])
        let api = CoffeeAPI(base: base, urlSession: session, tokens: tokens)
        await #expect(throws: APIError.signedOut) { try await api.send("POST", "session") }
        #expect(await tokens.refreshes == 1)
        #expect(await tokens.wasSignedOut)
    }

    @Test func anAccountWithoutCoffeeSaysSoAndStaysSignedIn() async {
        // Right after sign-up the account has no apps yet; once ISAC adds coffee, a refresh picks it up.
        let tokens = FakeTokens()
        let refusal = #"{"error": "This Apple account can't use Coffee"}"#
        let (session, base) = Stub.make([(403, refusal), (403, refusal)])
        let api = CoffeeAPI(base: base, urlSession: session, tokens: tokens)
        await #expect(throws: APIError(message: "This Apple account can't use Coffee", status: 403)) { try await api.send("POST", "session") }
        #expect(await tokens.refreshes == 1)
        #expect(await !tokens.wasSignedOut)
    }

    @Test func theStoreShowsTheRefusalInsteadOfConnecting() async {
        // 2026-12-06: an account without Coffee sat on "Connecting to the keeper..." for ever.
        let refusal = #"{"error": "This Apple account can't use Coffee"}"#
        let (session, base) = Stub.make(Array(repeating: (403, refusal), count: 8))
        let store = await Store(api: CoffeeAPI(base: base, urlSession: session, tokens: FakeTokens()))
        await store.refresh()
        #expect(await store.refusal == "This Apple account can't use Coffee")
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
    let (session, base) = Stub.make([])
    let api = CoffeeAPI(base: base, urlSession: session, tokens: tokens)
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
    let (session, base) = Stub.make([])
    let api = CoffeeAPI(base: base, urlSession: session, tokens: tokens)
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
