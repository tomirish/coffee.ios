import Foundation

/// One of this person's sign-ins, as the accounts list them.
struct SignedInDevice: Decodable, Identifiable, Equatable, Sendable {
    let id: UUID
    /// What the device called itself when it signed in; nil for a sign-in from before names.
    let name: String?
    let lastUsed: Date
    let thisDevice: Bool
}

extension SignedInDevice {
    /// A sign-in from before devices named themselves has no name.
    var label: String { name ?? "Unknown device" }

    /// By the day: a token refresh moves it about hourly, so "now" would claim more than it knows.
    func lastUsedText(now: Date, calendar: Calendar) -> String {
        if calendar.isDate(lastUsed, inSameDayAs: now) { return "Last used Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(lastUsed, inSameDayAs: yesterday) {
            return "Last used Yesterday"
        }
        let day = Date.FormatStyle(locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone)
            .month(.abbreviated).day()
        return "Last used \(lastUsed.formatted(day))"
    }
}

/// This person's sign-ins, listed and ended through the accounts' own functions
/// (coffee.ios supabase/migrations, own_sessions). Each acts only on the caller's own sessions.
struct SessionsAPI: Sendable {
    @MainActor static let live = SessionsAPI(base: Accounts.rest, tokens: Account.shared)

    var base: URL
    var urlSession: URLSession = .shared
    var tokens: any TokenSource

    /// Snake case, and last_used in Unix seconds.
    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }()

    func list() async throws -> [SignedInDevice] {
        try await Self.decoder.decode([SignedInDevice].self, from: call("my_sessions", [:]))
    }

    /// Names this device's sign-in, replacing any earlier name.
    func name(_ name: String) async throws {
        _ = try await call("name_my_session", ["name": name])
    }

    /// Ends one of this person's other sign-ins. One already gone is no error.
    func end(_ id: UUID) async throws {
        _ = try await call("end_my_session", ["id": id.uuidString.lowercased()])
    }

    /// Ends every sign-in of this person's but this device's.
    func endOthers() async throws {
        _ = try await call("end_my_other_sessions", [:])
    }

    private func call(_ function: String, _ body: [String: String]) async throws -> Data {
        var request = URLRequest(url: base.appending(path: "rpc/" + function))
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue(Accounts.key, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await SignedRequests(urlSession: urlSession, tokens: tokens).data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError(message: "No answer from the accounts") }
        guard (200..<300).contains(http.statusCode) else {
            throw APIError(message: "The accounts answered \(http.statusCode)", status: http.statusCode)
        }
        return data
    }
}

/// What this device calls itself in the list of sign-ins: its model, from a fixed map. iOS gives
/// apps the name the owner chose only with a special entitlement, so it isn't that.
enum DeviceName {
    private static let models = ["iPhone19,4": "iPhone Duo"]

    static func name(forModel model: String) -> String {
        models[model] ?? "iPhone"
    }

    static var current: String {
        #if targetEnvironment(simulator)
        return "iPhone Simulator"
        #else
        // Coffee run on a Mac reports the Mac's chip, not a model.
        if ProcessInfo.processInfo.isiOSAppOnMac { return "Mac" }
        var info = utsname()
        uname(&info)
        let model = withUnsafeBytes(of: &info.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
        return name(forModel: model)
        #endif
    }
}
