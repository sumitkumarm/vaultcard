import XCTest

final class DuplicateAuditUITests: XCTestCase {
    func testSettingsAuditFindsLegacyCopiesWithoutDeletingCards() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-seed-cards", "--ui-testing-seed-duplicate-card"]
        app.launch()
        app.buttons["tray.settings"].tap()
        let audit = app.buttons["settings.checkDuplicates"]
        XCTAssertTrue(audit.waitForExistence(timeout: 5))
        audit.tap()
        XCTAssertTrue(app.staticTexts["Potential duplicate cards found"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Checked 4 active and archived cards by their full card numbers on this device."].exists)
        XCTAssertTrue(app.staticTexts["Test Aurora"].exists)
        XCTAssertTrue(app.staticTexts["Legacy Duplicate"].exists)
        app.buttons["Done"].tap()
        app.buttons["tray.vault"].tap()
        let search = app.textFields["Search cards"]
        search.tap()
        search.typeText("Legacy Duplicate\n")
        XCTAssertTrue(app.staticTexts["Legacy Duplicate"].waitForExistence(timeout: 5))
    }
}
