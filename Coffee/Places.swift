import Foundation

/// A place marked on this phone: an office or home. Kept on the phone only (UserDefaults), never
/// sent anywhere: only the arrival time leaves it.
struct Place: Codable, Equatable {
    var latitude: Double
    var longitude: Double
}

/// The offices and home, saved as they change.
final class PlaceStore {
    @MainActor static let shared = PlaceStore(defaults: .standard)

    private let defaults: UserDefaults
    private struct Saved: Codable {
        var offices: [Place] = []
        var home: Place?
    }
    private var saved: Saved {
        didSet { defaults.set(try? JSONEncoder().encode(saved), forKey: "places") }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        saved = defaults.data(forKey: "places").flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
    }

    var offices: [Place] {
        get { saved.offices }
        set { saved.offices = newValue }
    }

    var home: Place? {
        get { saved.home }
        set { saved.home = newValue }
    }
}
