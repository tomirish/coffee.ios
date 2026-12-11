import Foundation

/// The keeper's leaving message (dev.tools apps/coffee: /api/v1/leaving): start the countdown
/// with the arrival time, cancel it, or send it now.
enum Leaving {
    /// When the message goes (the keeper's `send_at`).
    static func leave(homeAt: Date, _ api: CoffeeAPI) async throws -> Date {
        struct Ask: Encodable {
            var homeAt: Double
            enum CodingKeys: String, CodingKey { case homeAt = "home_at" }
        }
        struct Answer: Decodable { var sendAt: Double }
        let answer = try await api.send("POST", "leaving", body: Ask(homeAt: homeAt.timeIntervalSince1970), as: Answer.self)
        return Date(timeIntervalSince1970: answer.sendAt)
    }

    static func cancel(_ api: CoffeeAPI) async throws {
        try await api.send("DELETE", "leaving")
    }

    static func sendNow(_ api: CoffeeAPI) async throws {
        try await api.send("POST", "leaving/send")
    }
}
