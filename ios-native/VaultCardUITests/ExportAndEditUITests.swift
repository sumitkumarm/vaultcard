import XCTest

final class ExportAndEditUITests: XCTestCase {
    func testFilteredActivityExportAndRememberedEmail() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-seed-cards", "--ui-testing-seed-activity"]
        app.launch()
        app.buttons["cards.activity"].tap()
        let search = app.textFields["activity.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("Coffee\n")
        app.buttons["activity.export"].tap()
        XCTAssertTrue(app.staticTexts["Export 1 transaction matching your current search, filters, and sort order."].waitForExistence(timeout: 5))
        let email = app.textFields["activity.export.email"]
        if app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "In-app email is unavailable")).firstMatch.exists {
            XCTAssertFalse(app.buttons["activity.export.compose"].isEnabled)
        }
        email.tap()
        email.typeText("exports@example.com")
        XCTAssertEqual(email.value as? String, "exports@example.com")
        let remember = app.switches["activity.export.remember"]
        if remember.value as? String != "1" { remember.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap() }
        XCTAssertEqual(remember.value as? String, "1")
        app.buttons["activity.export.format"].tap()
        app.buttons["Excel (.xlsx)"].tap()
        app.buttons["activity.export.share"].tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 5))
        app.buttons["Close"].tap()
        app.buttons["Done"].tap()
        app.buttons["activity.export"].tap()
        XCTAssertEqual(app.textFields["activity.export.email"].value as? String, "exports@example.com")
        app.switches["activity.export.remember"].coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        app.buttons["Done"].tap()
    }

    func testEditingExpiryMarksCardNeedsRefresh() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-seed-cards", "--ui-testing-seed-activity"]
        app.launch()
        let search = app.textFields["Search cards"]
        search.tap()
        search.typeText("Aurora\n")
        let card = app.buttons["card.row.1111"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.tap()
        app.buttons["detail.edit"].tap()
        let expiry = app.textFields["detail.edit.expiry"]
        XCTAssertTrue(expiry.waitForExistence(timeout: 5))
        expiry.tap()
        let old = expiry.value as? String ?? ""
        expiry.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + "1030")
        app.buttons["detail.edit.save"].tap()
        XCTAssertTrue(app.buttons["detail.edit"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Never refreshed"].exists)
        XCTAssertTrue(app.staticTexts["Needs refresh"].exists)
    }
}
