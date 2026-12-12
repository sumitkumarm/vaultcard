import XCTest

final class CardAttentionUITests: XCTestCase {
    func testNeedsAttentionFilterShowsMismatchBadgeAndBalanceDetails() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing",
            "--ui-testing-seed-cards",
            "--ui-testing-seed-attention"
        ]
        app.launch()

        let needsAttention = app.buttons["cards.filter.needs-attention"]
        XCTAssertTrue(needsAttention.waitForExistence(timeout: 5))
        needsAttention.tap()
        XCTAssertEqual(needsAttention.value as? String, "Selected")
        XCTAssertTrue(needsAttention.label.contains("2"), needsAttention.label)

        let upToDate = app.buttons["cards.filter.up-to-date"]
        XCTAssertTrue(upToDate.waitForExistence(timeout: 5))
        upToDate.tap()
        XCTAssertEqual(upToDate.value as? String, "Selected")
        XCTAssertTrue(upToDate.label.contains("1"), upToDate.label)
        XCTAssertTrue(app.buttons["card.row.1111"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["card.row.1881"].exists)

        needsAttention.tap()
        XCTAssertEqual(needsAttention.value as? String, "Selected")
        XCTAssertTrue(needsAttention.label.contains("2"), needsAttention.label)

        let expandStack = app.buttons["cards.stack.expand"]
        XCTAssertTrue(expandStack.waitForExistence(timeout: 5))
        expandStack.tap()

        let atlas = app.buttons["card.row.1881"]
        let nova = app.buttons["card.row.4444"]
        XCTAssertTrue(atlas.waitForExistence(timeout: 5))
        XCTAssertTrue(nova.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["card.row.1111"].exists)

        let mismatchBadges = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "cards.balance-mismatch.")
        )
        let mismatchBadge = mismatchBadges.firstMatch
        XCTAssertTrue(mismatchBadge.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(mismatchBadges.count, 1)
        XCTAssertTrue(atlas.label.contains("Balance mismatch"), atlas.label)
        XCTAssertFalse(nova.label.contains("Balance mismatch"), nova.label)

        for _ in 0..<6 {
            if atlas.isHittable && mismatchBadge.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(atlas.isHittable)
        XCTAssertTrue(mismatchBadge.isHittable)
        attachScreenshot(named: "Needs Attention with balance mismatch", from: app)

        atlas.tap()
        let mismatchPanel = app.descendants(matching: .any)["detail.balance-mismatch"]
        XCTAssertTrue(mismatchPanel.waitForExistence(timeout: 5))
        for _ in 0..<6 {
            if app.staticTexts["Balance mismatch"].firstMatch.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(app.staticTexts["Balance mismatch"].firstMatch.isHittable)
        assertDisplayed("Reported balance", in: app)
        assertDisplayed("$120.00", in: app)
        assertDisplayed("Saved transaction total", in: app)
        assertDisplayed("$125.00", in: app)
        assertDisplayed("−$5.00", in: app)
        attachScreenshot(named: "Atlas balance mismatch details", from: app)
    }

    private func assertDisplayed(_ text: String, in app: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let match = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@", text)
        ).firstMatch
        XCTAssertTrue(match.waitForExistence(timeout: 5), "Expected ‘\(text)’ in balance details", file: file, line: line)
    }

    private func attachScreenshot(named name: String, from app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
