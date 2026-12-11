import XCTest
@testable import VaultCard

final class CardBalanceReconciliationTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 2_000_000)

    func testInitialLoadAndPurchaseReconcileToReportedBalance() {
        let card = card(balance: 125, transactions: [
            transaction("load", 200),
            transaction("spend", -75)
        ])

        XCTAssertEqual(CardBalanceReconciliation.evaluate(card), .matched)
    }

    func testPositiveAndNegativeGapsReportSignedDifference() {
        let transactions = [transaction("load", 200), transaction("spend", -75)]

        XCTAssertEqual(
            CardBalanceReconciliation.evaluate(card(balance: 125.01, transactions: transactions)),
            .mismatch(expected: 125, reported: 125.01, difference: 0.01)
        )
        XCTAssertEqual(
            CardBalanceReconciliation.evaluate(card(balance: 124.99, transactions: transactions)),
            .mismatch(expected: 125, reported: 124.99, difference: -0.01)
        )
    }

    func testCreditsRefundsReloadsAndFeesAllContributeTheirSavedSigns() {
        let card = card(balance: 123, transactions: [
            transaction("load", 100),
            transaction("purchase", -20),
            transaction("refund", 15),
            transaction("reload", 30),
            transaction("fee", -2)
        ])

        XCTAssertEqual(CardBalanceReconciliation.evaluate(card), .matched)
    }

    func testIdenticalSavedTransactionsAreCountedWithTheirFullMultiplicity() {
        let card = card(balance: -10, transactions: [
            transaction("duplicate-1", -5),
            transaction("duplicate-2", -5)
        ])

        XCTAssertEqual(CardBalanceReconciliation.evaluate(card), .matched)
    }

    func testCurrencyRoundingAvoidsBinaryFloatingPointNoise() {
        let card = card(balance: 0.30, transactions: [
            transaction("one", 0.1),
            transaction("two", 0.2)
        ])

        XCTAssertEqual(CardBalanceReconciliation.evaluate(card), .matched)
    }

    func testMissingBalanceAndEmptyZeroHistoryAreUnavailable() {
        XCTAssertEqual(CardBalanceReconciliation.evaluate(card(balance: nil, transactions: [])), .unavailable)
        XCTAssertEqual(CardBalanceReconciliation.evaluate(card(balance: 0, transactions: [])), .unavailable)
    }

    func testEmptyHistoryWithNonzeroBalanceIsAMismatch() {
        XCTAssertEqual(
            CardBalanceReconciliation.evaluate(card(balance: 8.25, transactions: [])),
            .mismatch(expected: 0, reported: 8.25, difference: 8.25)
        )
    }

    func testNonfiniteOrUnrepresentableAmountsAreUnavailable() {
        XCTAssertEqual(CardBalanceReconciliation.evaluate(card(balance: .infinity, transactions: [])), .unavailable)
        XCTAssertEqual(
            CardBalanceReconciliation.evaluate(card(balance: 1, transactions: [transaction("nan", .nan)])),
            .unavailable
        )
        XCTAssertEqual(
            CardBalanceReconciliation.evaluate(card(balance: 1, transactions: [transaction("huge", .greatestFiniteMagnitude)])),
            .unavailable
        )
    }

    func testNeedsAttentionIncludesStalenessAndFreshMismatches() {
        let freshMatch = card(balance: 5, transactions: [transaction("load", 5)], fetchedAt: now)
        let freshMismatch = card(balance: 4, transactions: [transaction("load", 5)], fetchedAt: now)
        let staleMatch = card(
            balance: 5,
            transactions: [transaction("load", 5)],
            fetchedAt: now.addingTimeInterval(-8 * 24 * 60 * 60)
        )

        XCTAssertFalse(freshMatch.needsAttention(at: now))
        XCTAssertTrue(freshMismatch.needsAttention(at: now))
        XCTAssertTrue(staleMatch.needsAttention(at: now))
        XCTAssertTrue(freshMismatch.needsAttention(at: now, refreshAfterDays: 1))
    }

    private func card(
        balance: Double?,
        transactions: [CardTransaction],
        fetchedAt: Date? = nil
    ) -> VaultCard {
        VaultCard(
            id: "card",
            nickname: nil,
            network: .visa,
            last4: "1111",
            expiry: "09/29",
            balance: balance,
            transactions: transactions,
            lastFetchedAt: fetchedAt,
            fetchFailureCount: 0,
            addedAt: now,
            refreshBlockedUntil: nil,
            credentialVersion: 1
        )
    }

    private func transaction(_ id: String, _ amount: Double) -> CardTransaction {
        CardTransaction(id: id, date: now, description: id, amount: amount)
    }
}
