import XCTest

final class ActivityMerchantsUITests: XCTestCase {
    func testTopMerchantsQuickSearchAndSelectedPeriod() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-seed-cards", "--ui-testing-seed-activity",
                               "--ui-testing-seed-signed-activity", "--ui-testing-seed-merchant-activity"]
        app.launch()
        app.buttons["cards.activity"].tap()
        let transactionSearch = app.textFields["activity.search"]
        XCTAssertTrue(transactionSearch.waitForExistence(timeout: 5))
        transactionSearch.tap()
        transactionSearch.typeText("market\n")
        let merchants = app.buttons["activity.merchants"]
        XCTAssertTrue(merchants.waitForExistence(timeout: 5))
        merchants.tap()
        let merchantRows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "activity.merchants.row."))
        XCTAssertEqual(merchantRows.count, 3)
        XCTAssertTrue(merchantRows.element(boundBy: 0).label.contains("Book Shop"))
        XCTAssertTrue(merchantRows.element(boundBy: 0).label.contains("30.00"))
        XCTAssertFalse(merchantRows.matching(NSPredicate(format: "label CONTAINS %@", "Initial load")).firstMatch.exists)
        let merchantSearch = app.textFields["activity.merchants.search"]
        merchantSearch.tap()
        merchantSearch.typeText("coffee\n")
        XCTAssertEqual(merchantRows.count, 1)
        merchantRows.firstMatch.tap()
        let transactions = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "activity.transaction."))
        XCTAssertEqual(transactions.count, 1)
        XCTAssertTrue(transactions.firstMatch.label.contains("Corner Coffee"))
        app.buttons["activity.export"].tap()
        XCTAssertTrue(app.staticTexts["Export 1 transaction matching your current search, filters, and sort order."].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        let removeMerchant = app.buttons["activity.filter.remove.merchant"]
        XCTAssertTrue(removeMerchant.waitForExistence(timeout: 5))
        removeMerchant.tap()
        XCTAssertTrue(app.staticTexts["6"].exists) // Summary includes rows outside the List viewport.

        app.buttons["activity.filters"].tap()
        app.buttons["activity.dateRange"].tap()
        app.buttons["Last 30 days"].tap()
        app.buttons["activity.filters.apply"].tap()
        merchants.tap()
        XCTAssertEqual(merchantRows.count, 1)
        XCTAssertTrue(merchantRows.firstMatch.label.contains("Corner Coffee"))
        XCTAssertTrue(merchantRows.firstMatch.label.contains("10.00"))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Top merchants for selected period"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.buttons["Done"].tap()
    }
}
