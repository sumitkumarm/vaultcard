import XCTest

final class DuplicateAuditUITests: XCTestCase {
    func testReviewDetailsReturnToSettingsAndSwipeDeleteKeepsTheRecommendedCopy() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-seed-cards", "--ui-testing-seed-duplicate-review"]
        app.launch()

        app.buttons["tray.settings"].tap()
        app.buttons["settings.checkDuplicates"].tap()
        XCTAssertTrue(app.navigationBars["Review Duplicates"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Test Aurora"].exists)
        XCTAssertTrue(app.staticTexts["Older Copy"].exists)

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Duplicate review comparison"
        attachment.lifetime = .keepAlways
        add(attachment)

        let coverage = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Transaction coverage")).firstMatch
        for _ in 0..<5 {
            if coverage.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(coverage.isHittable)
        coverage.tap()
        for _ in 0..<5 {
            if app.staticTexts["Market Groceries"].isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(app.staticTexts["Market Groceries"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Test Aurora: 1 · Older Copy: 0"].exists)
        coverage.tap()

        let olderCopyDetails = button(
            in: app,
            identifierPrefix: "duplicates.card.",
            labelContaining: "Older Copy"
        )
        XCTAssertTrue(olderCopyDetails.waitForExistence(timeout: 5))
        olderCopyDetails.tap()
        XCTAssertTrue(app.staticTexts["Older Copy"].waitForExistence(timeout: 5))

        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Review Duplicates"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))

        app.buttons["settings.checkDuplicates"].tap()
        XCTAssertTrue(app.navigationBars["Review Duplicates"].waitForExistence(timeout: 5))
        let olderCopyRow = button(
            in: app,
            identifierPrefix: "duplicates.card.",
            labelContaining: "Older Copy"
        )
        XCTAssertTrue(olderCopyRow.waitForExistence(timeout: 5))
        for _ in 0..<5 {
            if olderCopyRow.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(olderCopyRow.isHittable)
        olderCopyRow.swipeLeft()
        let swipeDelete = app.buttons["Delete"]
        XCTAssertTrue(swipeDelete.waitForExistence(timeout: 5))
        swipeDelete.tap()
        let confirmSwipeDelete = app.buttons.matching(identifier: "duplicates.confirmDelete").firstMatch
        XCTAssertTrue(confirmSwipeDelete.waitForExistence(timeout: 5))
        confirmSwipeDelete.tap()
        XCTAssertTrue(app.staticTexts["No duplicates found"].waitForExistence(timeout: 5))

        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        app.buttons["tray.vault"].tap()
        XCTAssertTrue(app.staticTexts["Test Aurora"].waitForExistence(timeout: 5))
    }

    func testBulkDeleteConfirmationLeavesOneCopyAndShowsEmptyState() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-seed-cards", "--ui-testing-seed-duplicate-card"]
        app.launch()

        app.buttons["tray.settings"].tap()
        app.buttons["settings.checkDuplicates"].tap()
        XCTAssertTrue(app.navigationBars["Review Duplicates"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Test Aurora"].exists)
        XCTAssertTrue(app.staticTexts["Legacy Duplicate"].exists)

        let legacyDuplicateSelection = button(
            in: app,
            identifierPrefix: "duplicates.select.",
            labelContaining: "Legacy Duplicate"
        )
        XCTAssertTrue(legacyDuplicateSelection.waitForExistence(timeout: 5))
        legacyDuplicateSelection.tap()
        let deleteSelected = app.buttons["duplicates.deleteSelected"]
        XCTAssertTrue(deleteSelected.waitForExistence(timeout: 5))
        deleteSelected.tap()

        let confirmDelete = app.buttons.matching(identifier: "duplicates.confirmDelete").firstMatch
        XCTAssertTrue(confirmDelete.waitForExistence(timeout: 5))
        XCTAssertTrue(confirmDelete.label.contains("Delete 1 Card"))
        confirmDelete.tap()
        XCTAssertTrue(app.staticTexts["No duplicates found"].waitForExistence(timeout: 5))

        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        app.buttons["tray.vault"].tap()
        XCTAssertTrue(app.staticTexts["Test Aurora"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Legacy Duplicate"].exists)
    }

    private func button(
        in app: XCUIApplication,
        identifierPrefix: String,
        labelContaining labelFragment: String
    ) -> XCUIElement {
        let predicate = NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
            identifierPrefix,
            labelFragment
        )
        return app.buttons.matching(predicate).firstMatch
    }

}
