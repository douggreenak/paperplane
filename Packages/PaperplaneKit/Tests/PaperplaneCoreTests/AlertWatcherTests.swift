import Foundation
import Testing

@testable import PaperplaneCore

struct AlertWatcherTests {
    private let home = Coordinate(latitude: 61, longitude: -150)
    private let start = Date(timeIntervalSince1970: 1_000_000)

    private func state(north: Double = 1, onGround: Bool = false) -> AircraftState {
        AircraftState(
            aircraft: Aircraft(icao24: ICAO24("abc123")!),
            coordinate: Coordinate(latitude: 61 + north, longitude: -150), onGround: onGround, positionTime: start,
            source: .mock)
    }

    private func titles(
        _ watcher: inout AlertWatcher, _ state: AircraftState, after seconds: TimeInterval
    ) -> [String] {
        watcher.observe(state, label: "N1", near: home, at: start.addingTimeInterval(seconds)).map(\.title)
    }

    @Test func tellsOfTakeOffAndLandingButNotTheFirstLook() {
        var watcher = AlertWatcher()
        #expect(titles(&watcher, state(onGround: true), after: 0).isEmpty)
        #expect(titles(&watcher, state(), after: 300) == ["N1 took off"])
        #expect(titles(&watcher, state(), after: 600).isEmpty)
        #expect(titles(&watcher, state(onGround: true), after: 900) == ["N1 landed"])
    }

    @Test func changeAfterALongSilenceIsNotNews() {
        var watcher = AlertWatcher()
        _ = titles(&watcher, state(onGround: true), after: 0)
        #expect(titles(&watcher, state(), after: 7200).isEmpty)
    }

    @Test func overheadAlertsOnceUntilItHasClearlyLeft() {
        var watcher = AlertWatcher()
        #expect(titles(&watcher, state(north: 0.05), after: 0) == ["N1 is nearly overhead"])
        // About 10 km: past the entry distance but not yet gone.
        #expect(titles(&watcher, state(north: 0.09), after: 60).isEmpty)
        #expect(titles(&watcher, state(north: 0.05), after: 120).isEmpty)
        #expect(titles(&watcher, state(north: 0.5), after: 180).isEmpty)
        #expect(titles(&watcher, state(north: 0.05), after: 240) == ["N1 is nearly overhead"])
    }

    @Test func airportProblemsAlertWhenNew() {
        var watcher = AlertWatcher()
        let notice = AirportNotice(
            airport: "ANC", kind: .delay, title: "Delays", details: [.init(label: "Reason", value: "Fog")])
        #expect(watcher.observe([notice, notice], at: "ANC").map(\.body) == ["Reason: Fog"])
        #expect(watcher.observe([notice], at: "ANC").isEmpty)
        #expect(watcher.observe([], at: "ANC").isEmpty)
        #expect(watcher.observe([notice], at: "ANC").count == 1)
    }

    @Test func checkLooksUpWatchedAircraftAndFAAAirports() async throws {
        var watcher = AlertWatcher()
        let provider = MockProvider(center: home)
        let first = try #require(ICAO24("f00000"))
        let position = try #require(try await provider.state(of: first)).coordinate
        let airports = ["ANC", "NRT"].compactMap { AirportDatabase.bundled.airport(code: $0) }
        let alerts = await watcher.check(
            aircraft: [WatchedAircraft(icao24: first, label: "N100PP")], airports: airports, near: position,
            provider: provider, info: MockAirportInfo())
        #expect(alerts.contains { $0.title == "N100PP is nearly overhead" })
        #expect(alerts.contains { $0.title.hasPrefix("ANC: ") })
        #expect(!alerts.contains { $0.title.hasPrefix("NRT") })
    }
}
