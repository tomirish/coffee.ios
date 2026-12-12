import Foundation

// The coffee keeper's /api/v1. Times are Unix seconds; the
// routine and a day's plan take "HH:MM" strings.

struct DayPlan: Encodable, Sendable {
    var start: String?
    var end: String?
    var skip: Bool?
}

struct APIError: Error, Equatable, LocalizedError {
    var message: String
    /// The HTTP status, when the error is an answer: 403 means this account can't use Coffee.
    var status: Int?
    var errorDescription: String? { message }

    /// The sign-in was refused even after a refresh: the app goes back to its sign-in screen.
    static let signedOut = APIError(message: "Signed out")
}

/// One Server-Sent Event per `data:` line. The keeper sends each event as `event:` then a
/// single `data:` line, and `: keepalive` comments in between.
struct SSEParser {
    private var event = "message"

    mutating func feed(_ line: String) -> (name: String, data: String)? {
        if line.isEmpty {
            event = "message"
        } else if line.hasPrefix("event:") {
            event = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
        } else if line.hasPrefix("data:") {
            let data = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            defer { event = "message" }
            return (event, data)
        }
        return nil
    }
}

/// Requests that carry the person's sign-in, for the keeper and the accounts alike.
struct SignedRequests: Sendable {
    var urlSession: URLSession
    /// Who is signed in; every request carries their token. None: sent as it is.
    var tokens: (any TokenSource)?

    /// Sends with the sign-in. Refused (401, or 403: from the keeper before ISAC has added Coffee
    /// to a new account, from the accounts for a sign-in that has ended): one refresh and one retry. Still 401, or the account itself refused: signed
    /// out. No connection is only an error: being offline never signs anyone out.
    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        guard let tokens else { return try await urlSession.data(for: request) }
        var request = request
        request.setValue("Bearer \(try await Self.ask(tokens) { try await $0.token() })", forHTTPHeaderField: "Authorization")
        var (data, response) = try await urlSession.data(for: request)
        guard [401, 403].contains((response as? HTTPURLResponse)?.statusCode) else { return (data, response) }
        request.setValue("Bearer \(try await Self.ask(tokens) { try await $0.refreshed() })", forHTTPHeaderField: "Authorization")
        (data, response) = try await urlSession.data(for: request)
        if (response as? HTTPURLResponse)?.statusCode == 401 {
            await tokens.signedOut()
            throw APIError.signedOut
        }
        return (data, response)
    }

    /// A token. When the accounts refused it (the token source throws `APIError.signedOut`),
    /// sign out; anything else, a network failure above all, is only passed on.
    private static func ask(
        _ tokens: any TokenSource, _ get: (any TokenSource) async throws -> String
    ) async throws -> String {
        do {
            return try await get(tokens)
        } catch let error as APIError where error == .signedOut {
            await tokens.signedOut()
            throw APIError.signedOut
        }
    }
}

struct CoffeeAPI: Sendable {
    /// The keeper, through the coffee Worker, which checks the sign-in (dev.tools
    /// apps/coffee/worker). One for the screens and Siri alike, sharing one sign-in.
    @MainActor static let live = CoffeeAPI(base: URL(string: "https://coffee-api.tomirish.net/")!, tokens: Account.shared)

    var base: URL
    var urlSession: URLSession = .shared
    /// Who is signed in; every request carries their token.
    var tokens: (any TokenSource)?

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()

    private func request(_ method: String, _ path: String, body: (any Encodable & Sendable)? = nil) throws -> URLRequest {
        var request = URLRequest(url: base.appending(path: "api/v1/" + path))
        request.httpMethod = method
        request.timeoutInterval = 15
        // The keeper refuses a POST or PUT that is not JSON (415 "send JSON"), so one with
        // nothing to say sends an empty object.
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        } else if method == "POST" || method == "PUT" {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data("{}".utf8)
        }
        return request
    }

    private func signed(_ request: URLRequest) async throws -> (Data, URLResponse) {
        try await SignedRequests(urlSession: urlSession, tokens: tokens).data(for: request)
    }

    func get<T: Decodable>(_ path: String, as type: T.Type) async throws -> T {
        let (data, response) = try await signed(request("GET", path))
        try Self.check(data, response)
        return try Self.decoder.decode(T.self, from: data)
    }

    func send(_ method: String, _ path: String, body: (any Encodable & Sendable)? = nil) async throws {
        let (data, response) = try await signed(request(method, path, body: body))
        try Self.check(data, response)
    }

    /// A write whose answer the app reads.
    func send<T: Decodable>(_ method: String, _ path: String, body: (any Encodable & Sendable)? = nil, as type: T.Type) async throws -> T {
        let (data, response) = try await signed(request(method, path, body: body))
        try Self.check(data, response)
        return try Self.decoder.decode(T.self, from: data)
    }

    static func check(_ data: Data, _ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw APIError(message: "No answer from the keeper") }
        guard (200..<300).contains(http.statusCode) else {
            struct Body: Decodable { var error: String }
            let text = (try? decoder.decode(Body.self, from: data))?.error
            throw APIError(message: text ?? "The keeper answered \(http.statusCode)", status: http.statusCode)
        }
    }

    /// Reads the live stream until it ends or fails; each event goes to `onEvent`.
    func stream(_ onEvent: @Sendable (String, Data) async -> Void) async throws {
        var request = try request("GET", "stream")
        request.timeoutInterval = 60  // The keeper sends a keepalive every 15 s.
        if let tokens {
            // A fresh token each time it opens; a refusal falls to the store's refresh, which retries.
            request.setValue("Bearer \(try await tokens.token())", forHTTPHeaderField: "Authorization")
        }
        let (bytes, response) = try await urlSession.bytes(for: request)
        try Self.check(Data(), response)
        var parser = SSEParser()
        for try await line in bytes.lines {
            if let event = parser.feed(line) {
                await onEvent(event.name, Data(event.data.utf8))
            }
        }
    }
}
