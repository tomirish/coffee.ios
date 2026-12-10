import Testing
@testable import Coffee

/// The dial's fill, shared by the app's ring and the widget.
@Suite struct DialFill {
    @Test func brewingFillsOverSixMinutes() {
        #expect(Dial.progress(state: "brewing", start: 0, until: 6000, at: 180) == 0.5)
        #expect(Dial.progress(state: "brewing", start: 0, until: 6000, at: 0) == 0.05)
        #expect(Dial.progress(state: "brewing", start: 0, until: 6000, at: 999) == 1)
    }

    @Test func warmingEmptiesTowardUntil() {
        #expect(Dial.progress(state: "warming", start: 0, until: 1000, at: 250) == 0.75)
    }

    @Test func offIsEmpty() {
        #expect(Dial.progress(state: "off", start: nil, until: nil, at: 0) == 0)
    }

    @Test func waitingIsFull() {
        #expect(Dial.progress(state: "waiting", start: nil, until: nil, at: 0) == 1)
    }
}
