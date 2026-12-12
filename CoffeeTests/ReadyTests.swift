import Foundation
import Testing
@testable import Coffee

/// Coffee's ready: this phone's choice, "Only when I'm home", and when it counts as away.
@Suite struct Ready {
    @Test func defaults() {
        let defaults = UserDefaults(suiteName: "ready-\(UUID())")!
        let store = ReadyStore(defaults: defaults)
        #expect(store.choice == .activity)
        #expect(store.homeOnly == true)
        #expect(store.inside == nil)
        store.choice = .notify
        store.homeOnly = false
        store.inside = false
        let again = ReadyStore(defaults: defaults)
        #expect(again.choice == .notify)
        #expect(again.homeOnly == false)
        #expect(again.inside == false)
    }

    @Test func choiceLabels() {
        #expect(ReadyChoice.allCases.map(\.label) == ["Live Activity", "Notification", "Off"])
    }

    /// Review Focus 2: no Home, no "Always", or never heard from the circle all count as home.
    @Test func awayNeedsHomeAlwaysAndOutside() {
        let home = Place(latitude: 47.0, longitude: -122.0)
        #expect(ReadyStore.away(homeOnly: true, home: home, always: true, inside: false))
        #expect(!ReadyStore.away(homeOnly: true, home: nil, always: true, inside: false))
        #expect(!ReadyStore.away(homeOnly: true, home: home, always: false, inside: false))
        #expect(!ReadyStore.away(homeOnly: true, home: home, always: true, inside: nil))
        #expect(!ReadyStore.away(homeOnly: true, home: home, always: true, inside: true))
        #expect(!ReadyStore.away(homeOnly: false, home: home, always: true, inside: false))
    }

    @Test func homeCircleOnlyWhenWanted() {
        let a = Place(latitude: 47.1, longitude: -122.1), h = Place(latitude: 47.0, longitude: -122.0)
        let office = PlaceWatcher.identifier(a), home = PlaceWatcher.identifier(home: h)
        #expect(PlaceWatcher.wanted(offices: [a], home: h, homeOnly: true, choice: .activity) == [office: a, home: h])
        #expect(PlaceWatcher.wanted(offices: [a], home: h, homeOnly: true, choice: .notify) == [office: a, home: h])
        #expect(PlaceWatcher.wanted(offices: [a], home: h, homeOnly: false, choice: .activity) == [office: a])
        #expect(PlaceWatcher.wanted(offices: [a], home: h, homeOnly: true, choice: .off) == [office: a])
        #expect(PlaceWatcher.wanted(offices: [a], home: nil, homeOnly: true, choice: .activity) == [office: a])
    }
}
