import XCTest

/// Drives the map with demo traffic, so no requests go to the live feeds.
@MainActor
final class MapUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-demoData", "YES", "-showsNight", "NO", "-mapAppearance", "standard"]
        app.launch()
    }

    func testTappingAnAircraftShowsItsCardAndGraph() {
        let markers = app.buttons.matching(identifier: "aircraftMarker")
        XCTAssertTrue(markers.firstMatch.waitForExistence(timeout: 30))
        let marker = markers.allElementsBoundByIndex.first { $0.isHittable }
        XCTAssertNotNil(marker)
        marker?.tap()
        XCTAssertTrue(app.staticTexts["Altitude"].waitForExistence(timeout: 10))
        attach("card")
        app.switches["Graph"].firstMatch.tapIfPresent(or: app.buttons["Graph"].firstMatch)
        attach("graph")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Altitude"].waitForNonExistence(timeout: 10))
    }

    func testSearchSelectsAnAircraft() {
        app.buttons["Search"].firstMatch.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("PPL105\n")
        let result = app.buttons.matching(identifier: "searchResult").firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 15))
        attach("search")
        result.tap()
        XCTAssertTrue(app.staticTexts["Altitude"].waitForExistence(timeout: 10))
        attach("searched")
    }

    func testNearbyListAndFilters() {
        app.buttons["Filters"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Reset"].waitForExistence(timeout: 10))
        attach("filters")
        app.buttons["Done"].firstMatch.tap()
        app.buttons["Nearby"].firstMatch.tap()
        let row = app.buttons.matching(identifier: "nearbyRow").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        attach("nearby")
        row.tap()
        XCTAssertTrue(app.staticTexts["Altitude"].waitForExistence(timeout: 10))
    }

    func testNightOverlayAndDarkStyle() {
        app.terminate()
        app.launchArguments = ["-demoData", "YES", "-showsNight", "YES", "-mapAppearance", "dark"]
        app.launch()
        XCTAssertTrue(app.buttons["Map options"].firstMatch.waitForExistence(timeout: 30))
        attach("night")
    }

    private func attach(_ name: String) {
        // Give animations and map tiles a moment.
        _ = XCTWaiter.wait(for: [expectation(description: name).inverted()], timeout: 2)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

extension XCTestExpectation {
    fileprivate func inverted() -> XCTestExpectation {
        isInverted = true
        return self
    }
}

extension XCUIElement {
    @MainActor
    fileprivate func tapIfPresent(or other: XCUIElement) {
        if exists { tap() } else { other.tap() }
    }
}
