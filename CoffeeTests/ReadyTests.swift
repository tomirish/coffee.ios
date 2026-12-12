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
}
