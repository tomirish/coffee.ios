import Foundation

/// A place set on this phone: an office or home, a centre and the circle around it. Kept on the
/// phone only (UserDefaults), never sent anywhere: only the arrival time leaves it.
struct Place: Codable, Equatable {
    /// iOS is unreliable at noticing an exit under 100 m.
    static let radii = 100.0...1000.0

    var name: String
    var latitude: Double
    var longitude: Double
    var radius: Double { didSet { radius = Self.clamp(radius) } }

    init(name: String = "", latitude: Double, longitude: Double, radius: Double = 150) {
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.radius = Self.clamp(radius)
    }

    private static func clamp(_ radius: Double) -> Double { min(max(radius, radii.lowerBound), radii.upperBound) }

    private enum CodingKeys: String, CodingKey { case name, latitude, longitude, radius }

    // Places saved before names and sizes were 150 m circles with no name.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: try c.decodeIfPresent(String.self, forKey: .name) ?? "",
                  latitude: try c.decode(Double.self, forKey: .latitude),
                  longitude: try c.decode(Double.self, forKey: .longitude),
                  radius: try c.decodeIfPresent(Double.self, forKey: .radius) ?? 150)
    }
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
