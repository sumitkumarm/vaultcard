import XCTest

final class TransactionCaptureUITests: XCTestCase {
    func testTransactionsArrivingBeforeBalancePersistOnCardDetail() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-seed-cards", "--ui-testing-low-refresh",
                               "--ui-testing-transactions-before-balance"]
        app.launch()
        let search = app.textFields["Search cards"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("Aurora\n")
        app.buttons["card.row.1111"].tap()
        app.buttons["detail.refresh"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Balance saved:")).firstMatch.waitForExistence(timeout: 8))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["detail.refresh"].waitForExistence(timeout: 5))
        app.scrollViews.firstMatch.swipeUp()
        XCTAssertTrue(app.staticTexts["Captured purchase"].waitForExistence(timeout: 5))
    }
}
