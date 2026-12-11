import XCTest

final class HomeSortUITests: XCTestCase {
    func testHeadingSortUpdatesOrderAndKeepsBulkSelectionHeading() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing",
            "--ui-testing-seed-cards",
            "--ui-testing-seed-activity",
            "--ui-testing-seed-zero-card"
        ]
        app.launch()

        let sortMenu = app.buttons["cards.sort"]
        XCTAssertTrue(sortMenu.waitForExistence(timeout: 5))
        XCTAssertEqual(sortMenu.value as? String, "Newest First")
        for _ in 0..<6 {
            if sortMenu.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(sortMenu.isHittable)

        sortMenu.tap()
        let highToLow = app.buttons["cards.sort.balanceHighToLow"]
        XCTAssertTrue(highToLow.waitForExistence(timeout: 3))
        highToLow.tap()
        XCTAssertEqual(sortMenu.value as? String, "Highest Balance First")

        let expandStack = app.buttons["cards.stack.expand"]
        XCTAssertTrue(expandStack.waitForExistence(timeout: 3))
        expandStack.tap()
        let aurora = app.buttons["card.row.1111"]
        let atlas = app.buttons["card.row.1881"]
        let nova = app.buttons["card.row.4444"]
        XCTAssertTrue(aurora.waitForExistence(timeout: 3))
        XCTAssertTrue(atlas.waitForExistence(timeout: 3))
        XCTAssertTrue(nova.waitForExistence(timeout: 3))
        XCTAssertLessThan(atlas.frame.minY, aurora.frame.minY)
        XCTAssertLessThan(nova.frame.minY, aurora.frame.minY)

        for _ in 0..<6 {
            if sortMenu.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(sortMenu.isHittable)
        sortMenu.tap()
        let lowToHigh = app.buttons["cards.sort.balanceLowToHigh"]
        XCTAssertTrue(lowToHigh.waitForExistence(timeout: 3))
        lowToHigh.tap()
        XCTAssertEqual(sortMenu.value as? String, "Lowest Balance First")

        for _ in 0..<6 {
            if aurora.isHittable { break }
            app.swipeDown()
        }
        XCTAssertTrue(aurora.isHittable)
        XCTAssertLessThan(aurora.frame.minY, atlas.frame.minY)
        XCTAssertLessThan(aurora.frame.minY, nova.frame.minY)

        let selectCards = app.buttons["cards.bulk.select"]
        for _ in 0..<6 {
            if selectCards.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(selectCards.isHittable)
        selectCards.tap()
        XCTAssertTrue(app.buttons["cards.bulk.cancel"].waitForExistence(timeout: 3))
        let selectAurora = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "cards.bulk.select.", "Test Aurora")).firstMatch
        for _ in 0..<6 {
            if selectAurora.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(selectAurora.isHittable)
        selectAurora.tap()

        XCTAssertEqual(selectAurora.value as? String, "Selected")
        XCTAssertTrue(app.staticTexts["1 Selected"].waitForExistence(timeout: 3))
    }
}
