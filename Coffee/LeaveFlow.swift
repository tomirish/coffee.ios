import Foundation

/// Leaving an office: the drive home from Apple Maps, then the keeper starts the countdown.
/// False when any step failed: the caller tells the sender (`failed`), so a message never
/// silently goes missing.
enum LeaveFlow {
    static let failed = "Couldn't send your leaving message"

    static func run(store: PlaceStore, travel: (Place) async throws -> TimeInterval, api: CoffeeAPI,
                    now: Date) async -> Bool {
        guard let home = store.home else { return false }
        do {
            let drive = try await travel(home)
            _ = try await Leaving.leave(homeAt: now.addingTimeInterval(drive), api)
            return true
        } catch {
            return false
        }
    }
}
