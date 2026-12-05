import XCTest
@testable import VaultCard

final class ActivityMerchantSummaryTests: XCTestCase {
    func testNamesCollapseWhitespaceAndGroupWithoutCaseSensitivity() {
        let summaries = ActivityMerchantSummary.ranked(from: [
            ActivityMerchantTransaction(description: "  Corner   Coffee\nShop ", amount: -3.25),
            ActivityMerchantTransaction(description: "corner coffee shop", amount: -6.75)
        ])

        XCTAssertEqual(summaries.count, 1)
        XCTAssertEqual(summaries[0].key, "corner coffee shop")
        XCTAssertEqual(summaries[0].name, "Corner Coffee Shop")
        XCTAssertEqual(summaries[0].spend, 10)
    }

    func testRankingExcludesCreditsInitialLoadsNonFiniteAmountsAndEmptyNames() {
        let summaries = ActivityMerchantSummary.ranked(from: [
            ActivityMerchantTransaction(description: "Coffee", amount: -10),
            ActivityMerchantTransaction(description: "Coffee", amount: 20),
            ActivityMerchantTransaction(description: "Coffee", amount: -.infinity),
            ActivityMerchantTransaction(description: "Coffee", amount: -100, isInitialLoad: true),
            ActivityMerchantTransaction(description: "  \n", amount: -5)
        ])

        XCTAssertEqual(summaries, [ActivityMerchantSummary(key: "coffee", name: "Coffee", spend: 10)])
    }

    func testLimitUsesSpendThenStableNormalizedNameKeyOrdering() {
        let summaries = ActivityMerchantSummary.ranked(from: [
            ActivityMerchantTransaction(description: "Zebra", amount: -20),
            ActivityMerchantTransaction(description: "Alpha", amount: -20),
            ActivityMerchantTransaction(description: "Middle", amount: -19),
            ActivityMerchantTransaction(description: "Tiny", amount: -1)
        ], limit: 2)

        XCTAssertEqual(summaries.map(\.key), ["alpha", "zebra"])
        XCTAssertEqual(summaries.map(\.spend), [20, 20])
    }
    func testDefaultRankingReturnsTenHighestSpendingMerchants() {
        let transactions = (1...12).map {
            ActivityMerchantTransaction(description: "Merchant \($0)", amount: -Double($0))
        }
        let top = ActivityMerchantSummary.ranked(from: transactions)
        XCTAssertEqual(top.count, 10)
        XCTAssertEqual(top.map(\.spend), (3...12).reversed().map(Double.init))
    }

}
