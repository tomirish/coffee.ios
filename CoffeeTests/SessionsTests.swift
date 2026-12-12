import Foundation
import Testing
@testable import Coffee

/// The accounts' own-sessions calls (coffee.ios supabase/migrations, own_sessions).
@Suite struct Sessions {
    /// A SessionsAPI on a stub host, its base the accounts' /rest/v1/ like the live one.
    private func api(_ replies: [(Int, String)], tokens: any TokenSource = FakeTokens()) -> (SessionsAPI, URL) {
        let (session, host) = Stub.make(replies)
        return (SessionsAPI(base: host.appending(path: "rest/v1/"), urlSession: session, tokens: tokens), host)
    }

    private func body(_ request: URLRequest?) -> [String: String]? {
        guard let data = request?.httpBody else { return nil }
        return try? JSONDecoder().decode([String: String].self, from: data)
    }

    @Test func listDecodesTheDevices() async throws {
        let id = UUID(uuidString: "00000000-0000-4000-8000-0000000000a1")!
        let (sessions, _) = api([(200, #"[{"id":"00000000-0000-4000-8000-0000000000a1","name":null,"last_used":1765400000,"this_device":true}]"#)])
        let devices = try await sessions.list()
        #expect(devices == [SignedInDevice(id: id, name: nil, lastUsed: Date(timeIntervalSince1970: 1765400000), thisDevice: true)])
    }

    @Test func everyCallCarriesTheKeyAndTheSignIn() async throws {
        let (sessions, host) = api([(200, "[]")])
        _ = try await sessions.list()
        let request = Stub.seen(host).first
        #expect(request?.httpMethod == "POST")
        #expect(request?.url?.path() == "/rest/v1/rpc/my_sessions")
        #expect(request?.value(forHTTPHeaderField: "apikey") == Accounts.key)
        #expect(request?.value(forHTTPHeaderField: "Authorization") == "Bearer old")
        #expect(request?.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(body(request) == [:])
    }

    @Test func nameSendsTheName() async throws {
        let (sessions, host) = api([(204, "")])
        try await sessions.name("iPhone Duo")
        let request = Stub.seen(host).first
        #expect(request?.url?.path() == "/rest/v1/rpc/name_my_session")
        #expect(body(request) == ["name": "iPhone Duo"])
    }

    @Test func endSendsTheId() async throws {
        let (sessions, host) = api([(204, "")])
        try await sessions.end(UUID(uuidString: "00000000-0000-4000-8000-0000000000a2")!)
        let request = Stub.seen(host).first
        #expect(request?.url?.path() == "/rest/v1/rpc/end_my_session")
        #expect(body(request) == ["id": "00000000-0000-4000-8000-0000000000a2"])
    }

    /// Review Focus 1: after an hour in the background the token is stale. The call must refresh
    /// and go through, never do nothing.
    @Test func endOthersRefreshesOnARejectedToken() async throws {
        let tokens = FakeTokens()
        let (sessions, host) = api([(401, #"{"code":"PGRST301","message":"JWT expired"}"#), (204, "")], tokens: tokens)
        try await sessions.endOthers()
        let seen = Stub.seen(host)
        #expect(seen.count == 2)
        #expect(seen.last?.url?.path() == "/rest/v1/rpc/end_my_other_sessions")
        #expect(seen.last?.value(forHTTPHeaderField: "Authorization") == "Bearer fresh")
        #expect(await tokens.refreshes == 1)
        #expect(await !tokens.wasSignedOut)
    }

    @Test func aRefusedRefreshSignsOut() async {
        let tokens = RefusedTokens()
        let (sessions, _) = api([], tokens: tokens)
        await #expect(throws: APIError.signedOut) { try await sessions.list() }
        #expect(await tokens.wasSignedOut)
    }

    @Test func aFailedCallSaysWhatTheAccountsAnswered() async {
        let (sessions, _) = api([(500, #"{"message":"oops"}"#)])
        await #expect(throws: APIError(message: "The accounts answered 500", status: 500)) { try await sessions.endOthers() }
    }
}

@Test(arguments: [("iPhone19,4", "iPhone Duo"), ("iPhone99,9", "iPhone")])
func theModelNamesTheDevice(model: String, name: String) {
    #expect(DeviceName.name(forModel: model) == name)
}

@Suite struct DeviceRows {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    /// 2026-12-11 12:00 UTC.
    private let now = Date(timeIntervalSince1970: 1_796_990_400)

    private func device(_ lastUsed: Date, name: String? = "iPhone Duo") -> SignedInDevice {
        SignedInDevice(id: UUID(uuidString: "00000000-0000-4000-8000-0000000000a2")!, name: name, lastUsed: lastUsed, thisDevice: false)
    }

    @Test func lastUsedReadsByTheDay() {
        #expect(device(now.addingTimeInterval(-60)).lastUsedText(now: now, calendar: calendar) == "Last used Today")
        #expect(device(now.addingTimeInterval(-86_400)).lastUsedText(now: now, calendar: calendar) == "Last used Yesterday")
        // 2026-12-06 09:00 UTC
        #expect(device(Date(timeIntervalSince1970: 1_796_547_600)).lastUsedText(now: now, calendar: calendar) == "Last used Dec 6")
    }

    @Test func anUnnamedSessionIsAnUnknownDevice() {
        #expect(device(now, name: nil).label == "Unknown device")
        #expect(device(now).label == "iPhone Duo")
    }
}
