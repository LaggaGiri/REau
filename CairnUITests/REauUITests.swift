import XCTest

final class REauUITests: XCTestCase {
    func testHomeDashboardShowsRealConnectionAndGPSStates() {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.staticTexts["HIMALAYAN 450"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["MOTORCYCLE"].exists)
        XCTAssertTrue(app.staticTexts["Not connected"].exists)
        XCTAssertTrue(app.staticTexts["Waiting for GPS fix"].exists)
    }

    func testNavigationRequiresExplicitOnlineServicesConsent() {
        let app = XCUIApplication()
        app.launch()

        app.tabBars.buttons["Navigate"].tap()
        let destinationField = app.textFields["Search a place (e.g. Manali)"]
        XCTAssertTrue(destinationField.waitForExistence(timeout: 5))
        destinationField.tap()
        destinationField.typeText("Test destination")
        app.buttons["Search"].tap()

        let consent = app.alerts["Allow online map services?"]
        XCTAssertTrue(consent.waitForExistence(timeout: 5))
        XCTAssertTrue(consent.staticTexts.containing(NSPredicate(
            format: "label CONTAINS %@", "Apple Maps"
        )).firstMatch.exists)
        consent.buttons["Not now"].tap()
        XCTAssertFalse(consent.exists)
    }
}
