import PaperplaneCore
import Testing

@testable import PaperplaneAirports

struct AirportScreenTests {
    @Test func savedAirportsToggle() {
        var saved = SavedAirports(storage: "")
        saved.storage = saved.toggling("ANC")
        saved.storage = saved.toggling("SEA")
        #expect(saved.codes == ["ANC", "SEA"])
        saved.storage = saved.toggling("ANC")
        #expect(saved.codes == ["SEA"])
    }

    @Test func weatherText() {
        #expect(WeatherFormat.temperature(0, units: .imperial) == "32°F")
        #expect(WeatherFormat.wind(Wind(direction: 70, speed: 0, gust: nil), units: .aviation) == "Calm")
        #expect(
            WeatherFormat.wind(Wind(direction: nil, speed: 10 * 1852.0 / 3600, gust: nil), units: .aviation)
                == "Variable at 10 kt")
        #expect(WeatherFormat.pressure(1013.25, units: .aviation) == "29.92 inHg")
    }

    @Test func faaCoverageIsUSOnly() throws {
        let database = AirportDatabase.bundled
        #expect(WeatherFormat.hasFAAStatus(try #require(database.airport(code: "ANC"))))
        #expect(WeatherFormat.hasFAAStatus(try #require(database.airport(code: "SEA"))))
        #expect(!WeatherFormat.hasFAAStatus(try #require(database.airport(code: "LHR"))))
    }
}
