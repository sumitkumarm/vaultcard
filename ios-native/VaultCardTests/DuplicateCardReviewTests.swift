import Foundation
import XCTest
@testable import VaultCard

final class DuplicateCardReviewTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 2_000_000_000)

    func testEqualTransactionCountsWithDifferentHistoryCannotBeDeleted() throws {
        let purchase = transaction("Coffee Shop", amount: -8)
        let refund = transaction("Grocery Store", amount: -8)
        let cards = [card("a", balance: 12, transactions: [purchase], fetchedDaysAgo: 1),
                     card("b", balance: 12, transactions: [refund], fetchedDaysAgo: 1)]

        let snapshot = try review(cards, credentials: ["a": credentials(), "b": credentials()])
        let assessment = snapshot.assessDeletion(["a"])

        XCTAssertFalse(assessment.isAllowed)
        XCTAssertTrue(assessment.reason.contains("Transaction history"))
        XCTAssertNil(snapshot.groups.first?.recommendedKeepID)
        XCTAssertEqual(snapshot.groups.first?.historySummary, "Transaction histories differ")
    }

    func testHistoryMustRetainRepeatedTransactionMultiplicity() throws {
        let sale = transaction("Market", amount: -4)
        let source = card("a", balance: 12, transactions: [sale, sale], fetchedDaysAgo: 1)
        let keeper = card("b", balance: 12, transactions: [sale], fetchedDaysAgo: 1)
        let snapshot = try review([source, keeper], credentials: ["a": credentials(), "b": credentials()])

        XCTAssertFalse(snapshot.assessDeletion(["a"]).isAllowed)
        XCTAssertTrue(snapshot.assessDeletion(["a"]).reason.contains("Transaction history"))
    }

    func testMissingOrConflictingCredentialsBlockRemoval() throws {
        let cards = [card("a"), card("b")]
        let missingCVV = try review(cards, credentials: ["a": credentials(cvv: ""), "b": credentials()])
        XCTAssertFalse(missingCVV.assessDeletion(["b"]).isAllowed)
        XCTAssertTrue(missingCVV.assessDeletion(["b"]).reason.contains("CVV or PIN"))

        let conflictingExpiry = try review(cards, credentials: ["a": credentials(expiry: ""), "b": credentials()])
        XCTAssertFalse(conflictingExpiry.assessDeletion(["a"]).isAllowed)
        XCTAssertTrue(conflictingExpiry.assessDeletion(["a"]).reason.contains("Expiry"))

        let changedExpiry = try review(cards, credentials: ["a": credentials(expiry: "09/29"), "b": credentials(expiry: "10/29")])
        XCTAssertFalse(changedExpiry.assessDeletion(["a"]).isAllowed)
        XCTAssertTrue(changedExpiry.assessDeletion(["a"]).reason.contains("Expiry"))

        let conflictingCVV = try review(cards, credentials: ["a": credentials(cvv: "123"), "b": credentials(cvv: "456")])
        XCTAssertFalse(conflictingCVV.assessDeletion(["a"]).isAllowed)
        XCTAssertTrue(conflictingCVV.assessDeletion(["a"]).reason.contains("CVV or PIN"))
    }

    func testLegacySecurityValuesAreComparedWithoutDroppingCharacters() throws {
        let snapshot = try review([card("a"), card("b")], credentials: [
            "a": credentials(cvv: "123A"), "b": credentials(cvv: "123B")
        ])
        XCTAssertFalse(snapshot.assessDeletion(["a"]).isAllowed)
        XCTAssertFalse(snapshot.assessDeletion(["b"]).isAllowed)
    }

    func testFreshNewerCopyCanReplaceOlderCopyButStaleCopyCannot() throws {
        let history = transaction("Cafe", amount: -3)
        let old = card("a", balance: 9, transactions: [history], fetchedDaysAgo: 5)
        let fresh = card("b", balance: 7, transactions: [history], fetchedDaysAgo: 1)
        let freshReview = try review([old, fresh], credentials: ["a": credentials(), "b": credentials()])
        XCTAssertTrue(freshReview.assessDeletion(["a"]).isAllowed)
        XCTAssertEqual(freshReview.groups.first?.recommendedKeepID, "b")
        XCTAssertEqual(freshReview.groups.first?.cards.first?.id, "b")

        let stale = card("b", balance: 7, transactions: [history], fetchedDaysAgo: 10)
        let staleReview = try review([old, stale], credentials: ["a": credentials(), "b": credentials()])
        XCTAssertFalse(staleReview.assessDeletion(["a"]).isAllowed)
        XCTAssertTrue(staleReview.assessDeletion(["a"]).reason.contains("stale"))
    }

    func testMultiSelectRequiresOneRemainingSupersetAndMapsEveryDeletedCard() throws {
        let first = transaction("Coffee", amount: -3)
        let second = transaction("Market", amount: -5)
        let cards = [card("a", balance: 8, transactions: [first], fetchedDaysAgo: 1),
                     card("b", balance: 8, transactions: [second], fetchedDaysAgo: 1),
                     card("c", balance: 8, transactions: [first, second], fetchedDaysAgo: 1)]
        let snapshot = try review(cards, credentials: Dictionary(uniqueKeysWithValues: cards.map { ($0.id, credentials()) }))

        let assessment = snapshot.assessDeletion(["a", "b"])
        XCTAssertTrue(assessment.isAllowed)
        XCTAssertEqual(assessment.keepersByDeletedID, ["a": "c", "b": "c"])
        XCTAssertFalse(snapshot.assessDeletion(["a", "b", "c"]).isAllowed)
    }

    func testRejectsUnknownIDsAndMasksNumberWithoutReturningCredentials() throws {
        let cards = [card("a"), card("b")]
        let snapshot = try review(cards, credentials: ["a": credentials(), "b": credentials()])

        XCTAssertFalse(snapshot.assessDeletion(["missing"]).isAllowed)
        let group = try XCTUnwrap(snapshot.groups.first)
        XCTAssertEqual(group.maskedNumber, "4111••••••••1111")
        XCTAssertEqual(group.cards.first?.maskedNumber, group.maskedNumber)
        XCTAssertFalse(String(describing: group).contains("4111111111111111"))
        XCTAssertFalse(String(describing: group).contains("9876"))
        XCTAssertFalse(String(describing: group).contains("0123"))
        XCTAssertFalse(String(describing: group).contains("123"))
    }

    func testTransactionIdentityNormalizesDescriptionAndPreservesSignedAmount() {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let a = CardTransaction(date: date, description: "  Coffee   SHOP ", amount: -2.5)
        let b = CardTransaction(date: date, description: "coffee shop", amount: -2.5)
        let positive = CardTransaction(date: date, description: "coffee shop", amount: 2.5)

        XCTAssertTrue(DuplicateCardReview.transactionsMatch(a, b))
        XCTAssertFalse(DuplicateCardReview.transactionsMatch(a, positive))
    }

    private func review(_ cards: [VaultCard], credentials: [String: CardCredentials]) throws -> DuplicateCardReviewSnapshot {
        try DuplicateCardReview.make(cards: cards, credentialsForCard: { id in
            guard let value = credentials[id] else { throw VaultError.credentialUnavailable }
            return value
        }, now: now)
    }

    private func card(
        _ id: String,
        balance: Double? = nil,
        transactions: [CardTransaction] = [],
        fetchedDaysAgo: Double? = nil
    ) -> VaultCard {
        let fetchedAt = fetchedDaysAgo.map { now.addingTimeInterval(-$0 * 24 * 60 * 60) }
        return VaultCard(
            id: id,
            nickname: id,
            network: .visa,
            last4: "1111",
            expiry: "09/29",
            balance: balance,
            transactions: transactions,
            lastFetchedAt: fetchedAt,
            fetchFailureCount: 0,
            addedAt: Date(timeIntervalSince1970: Double(id.unicodeScalars.first?.value ?? 0)),
            refreshBlockedUntil: nil,
            credentialVersion: 1
        )
    }

    private func credentials(expiry: String = "09/29", cvv: String = "123", pin: String = "0123") -> CardCredentials {
        CardCredentials(cardNumber: "4111 1111 1111 1111", expiry: expiry, cvv: cvv, pin: pin)
    }

    private func transaction(_ description: String, amount: Double) -> CardTransaction {
        CardTransaction(date: Date(timeIntervalSince1970: 1_700_000_000), description: description, amount: amount)
    }
}
