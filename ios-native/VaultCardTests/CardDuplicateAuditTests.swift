import SwiftData
import XCTest
@testable import VaultCard

@MainActor
final class CardDuplicateAuditTests: XCTestCase {
    func testAddingExactActiveOrArchivedDuplicateIsRejectedWithSafeCardDetails() throws {
        let (model, repository, _) = try makeModel()
        let cardID = try model.addCard(input("4111111111111111", nickname: "Coffee Shop"))

        XCTAssertThrowsError(try model.addCard(input("4111 1111 1111 1111", nickname: "Second Copy"))) { error in
            XCTAssertEqual(
                error as? VaultError,
                .validation("This card is already saved as Coffee Shop, ending in 1111.")
            )
        }
        XCTAssertEqual(model.cards.map(\.id), [cardID])

        try repository.archiveCard(id: cardID)
        model.reloadCards()
        XCTAssertThrowsError(try model.addCard(input("4111111111111111", nickname: "Archived Copy"))) { error in
            XCTAssertEqual(
                error as? VaultError,
                .validation("This card is already saved as Coffee Shop, ending in 1111 (archived).")
            )
        }
        XCTAssertEqual(model.cards.count, 1)
    }

    func testSameLastFourWithDifferentFullNumberIsAllowed() throws {
        let (model, _, _) = try makeModel()

        _ = try model.addCard(input("4111111111111111", nickname: "First"))
        _ = try model.addCard(input("4000000000061111", nickname: "Second"))

        XCTAssertEqual(model.cards.count, 2)
        XCTAssertEqual(Set(model.cards.map(\.last4)), ["1111"])
    }

    func testCredentialEditRejectsOtherCardButAllowsItsOwnNumber() throws {
        let (model, repository, _) = try makeModel()
        let originalID = try model.addCard(input("4111111111111111", nickname: "Original"))
        _ = try model.addCard(input("5555555555554444", nickname: "Other Card"))
        let originalCredentials = try repository.getCredentials(cardID: originalID)

        XCTAssertThrowsError(
            try model.saveEditedCredentials(
                cardID: originalID,
                cardNumber: "5555 5555 5555 4444",
                expiry: "09/29",
                cvv: "456"
            )
        ) { error in
            XCTAssertEqual(
                error as? VaultError,
                .validation("This card is already saved as Other Card, ending in 4444.")
            )
        }
        XCTAssertEqual(try repository.getCredentials(cardID: originalID), originalCredentials)

        try model.saveEditedCredentials(
            cardID: originalID,
            cardNumber: "4111 1111 1111 1111",
            expiry: "10/29",
            cvv: "123"
        )
        XCTAssertEqual(try repository.getCredentials(cardID: originalID).cardNumber, "4111111111111111")
        XCTAssertEqual(try repository.getCredentials(cardID: originalID).expiry, "10/29")
    }

    func testCredentialEditAllowsLegacyDuplicateWhenPANIsUnchanged() throws {
        let (model, repository, _) = try makeModel()
        _ = try repository.addCard(input("4111111111111111", nickname: "Original"))
        let legacyID = try repository.addCard(input("4111111111111111", nickname: "Legacy Copy"))

        try model.saveEditedCredentials(
            cardID: legacyID,
            cardNumber: "4111 1111 1111 1111",
            expiry: "10/30",
            cvv: "456"
        )

        let saved = try repository.getCredentials(cardID: legacyID)
        XCTAssertEqual(saved.cardNumber, "4111111111111111")
        XCTAssertEqual(saved.expiry, "10/30")
        XCTAssertEqual(saved.cvv, "456")
    }

    func testDeleteDuplicateCardsRechecksHistoryAndRetainsBothCardsWhenKeeperChanges() throws {
        let (model, repository, _) = try makeModel()
        let keeperID = try repository.addCard(input("4111111111111111", nickname: "Keeper"))
        let copyID = try repository.addCard(input("4111111111111111", nickname: "Copy"))
        let coffee = CardTransaction(id: "coffee", date: Date(timeIntervalSince1970: 1_700_000_000), description: "Corner Coffee", amount: -8.50)
        let copyCoffee = CardTransaction(id: "copy-coffee", date: coffee.date, description: coffee.description, amount: coffee.amount)
        let groceries = CardTransaction(id: "groceries", date: Date(timeIntervalSince1970: 1_700_003_600), description: "Market Groceries", amount: -25)
        let newCopyTransaction = CardTransaction(id: "copy-only", date: Date(timeIntervalSince1970: 1_700_007_200), description: "Copy Only", amount: -3)
        let fetchedAt = Date()
        try repository.applyBalanceResult(
            cardID: keeperID,
            result: BalanceResult(balance: 66.50, transactions: [coffee, groceries], fetchedAt: fetchedAt)
        )
        try repository.applyBalanceResult(
            cardID: copyID,
            result: BalanceResult(balance: 91.50, transactions: [copyCoffee], fetchedAt: fetchedAt.addingTimeInterval(-60))
        )

        let reviewed = try model.makeDuplicateReview()
        XCTAssertTrue(reviewed.assessDeletion([copyID]).isAllowed)

        // A refresh changes the selected copy after review. The previously safe keeper no longer covers its history.
        try repository.applyBalanceResult(
            cardID: copyID,
            result: BalanceResult(balance: 88.50, transactions: [copyCoffee, newCopyTransaction], fetchedAt: Date())
        )

        XCTAssertThrowsError(try model.deleteDuplicateCards(ids: [copyID])) { error in
            guard case let VaultError.validation(message) = error else {
                return XCTFail("Expected the changed history to block deletion, got \(error).")
            }
            XCTAssertTrue(message.contains("Transaction history is not fully retained."))
        }
        XCTAssertEqual(Set(try repository.getCards().map(\.id)), [keeperID, copyID])
        XCTAssertEqual(try repository.getCredentials(cardID: keeperID), input("4111111111111111", nickname: "Keeper").credentials)
        XCTAssertEqual(try repository.getCredentials(cardID: copyID), input("4111111111111111", nickname: "Copy").credentials)
        XCTAssertEqual(try repository.getCard(id: keeperID)?.transactions.count, 2)
        let retainedCopyTransactions = try XCTUnwrap(repository.getCard(id: copyID)?.transactions)
        XCTAssertEqual(retainedCopyTransactions.count, 2)
        XCTAssertTrue(retainedCopyTransactions.contains(where: { $0.id == newCopyTransaction.id }))
    }

    func testDeletingDuplicatePreservesManualInitialLoadOverrideOnMatchingKeeperTransaction() throws {
        let (model, repository, _) = try makeModel()
        let keeperID = try repository.addCard(input("4111111111111111", nickname: "Keeper"))
        let copyID = try repository.addCard(input("4111111111111111", nickname: "Copy"))
        let transactionDate = Date(timeIntervalSince1970: 1_700_000_000)
        let keeperLoad = CardTransaction(id: "keeper-load", date: transactionDate, description: "Manual Load", amount: 50)
        let copyLoad = CardTransaction(id: "copy-load", date: transactionDate, description: "Manual Load", amount: 50)
        let fetchedAt = Date()
        try repository.applyBalanceResult(
            cardID: keeperID,
            result: BalanceResult(balance: 150, transactions: [keeperLoad], fetchedAt: fetchedAt)
        )
        try repository.applyBalanceResult(
            cardID: copyID,
            result: BalanceResult(balance: 160, transactions: [copyLoad], fetchedAt: fetchedAt.addingTimeInterval(-60))
        )
        model.reloadCards()
        model.setTransactionInitialLoad(cardID: copyID, transactionID: copyLoad.id, isInitialLoad: false)
        model.routePath = [.duplicates, .detail(copyID)]

        let sourceKey = TransactionInitialLoad.key(cardID: copyID, transactionID: copyLoad.id)
        let keeperKey = TransactionInitialLoad.key(cardID: keeperID, transactionID: keeperLoad.id)
        XCTAssertEqual(model.settings.transactionInitialLoadOverrides[sourceKey], false)

        try model.deleteCard(id: copyID)

        XCTAssertEqual(model.routePath, [.duplicates])
        XCTAssertTrue(try model.makeDuplicateReview().groups.isEmpty)
        XCTAssertNil(try repository.getCard(id: copyID))
        XCTAssertEqual(model.settings.transactionInitialLoadOverrides[keeperKey], false)
        XCTAssertNil(model.settings.transactionInitialLoadOverrides[sourceKey])
        let retainedKeeper = try XCTUnwrap(repository.getCard(id: keeperID))
        XCTAssertTrue(TransactionInitialLoad.ids(for: retainedKeeper, overrides: model.settings.transactionInitialLoadOverrides).isEmpty)
    }

    func testDeletingAllDuplicateCopiesIsRejectedAndRetainsBothCards() throws {
        let (model, repository, _) = try makeModel()
        let firstID = try repository.addCard(input("4111111111111111", nickname: "First"))
        let secondID = try repository.addCard(input("4111111111111111", nickname: "Second"))
        let fetchedAt = Date()
        for id in [firstID, secondID] {
            try repository.applyBalanceResult(
                cardID: id,
                result: BalanceResult(balance: 25, transactions: [], fetchedAt: fetchedAt)
            )
        }

        XCTAssertThrowsError(try model.deleteDuplicateCards(ids: [firstID, secondID])) { error in
            guard case let VaultError.validation(message) = error else {
                return XCTFail("Expected deletion to require a remaining copy, got \(error).")
            }
            XCTAssertTrue(message.contains("Keep at least one copy"))
        }
        XCTAssertEqual(Set(try repository.getCards().map(\.id)), [firstID, secondID])
        XCTAssertEqual(try repository.getCard(id: firstID)?.balance, 25)
        XCTAssertEqual(try repository.getCard(id: secondID)?.balance, 25)
        XCTAssertEqual(try repository.getCredentials(cardID: firstID), input("4111111111111111", nickname: "First").credentials)
        XCTAssertEqual(try repository.getCredentials(cardID: secondID), input("4111111111111111", nickname: "Second").credentials)
    }

    func testDuplicateAuditGroupsExactNumbersAndSerializesOnlySafeFields() throws {
        let (_, repository, _) = try makeModel(ids: ["audit-a", "audit-b", "audit-suffix"])
        let firstID = try repository.addCard(input("4111111111111111", nickname: "Safe Alpha"))
        let archivedID = try repository.addCard(input("4111 1111 1111 1111", nickname: "Safe Beta"))
        let sameSuffixID = try repository.addCard(input("4000000000061111", nickname: "Suffix Neighbor"))
        try repository.archiveCard(id: archivedID)

        let checkedAt = Date(timeIntervalSince1970: 0)
        let cards = try repository.getCards()
        let report = try CardDuplicateAudit.makeReport(cards: cards, checkedAt: checkedAt) { cardID in
            try repository.getCredentials(cardID: cardID)
        }
        let encoded = try CardDuplicateAudit.encodedReport(report)
        let json = try XCTUnwrap(String(data: encoded, encoding: .utf8))

        XCTAssertEqual(report.checkedAt, checkedAt)
        XCTAssertEqual(report.cardCount, 3)
        XCTAssertEqual(report.groups.count, 1)
        XCTAssertEqual(report.groups[0].cards.map(\.id), [firstID, archivedID].sorted())
        XCTAssertEqual(report.groups[0].cards.map(\.last4), ["1111", "1111"])
        XCTAssertEqual(report.groups[0].cards.first(where: { $0.id == archivedID })?.isArchived, true)
        XCTAssertFalse(report.groups.flatMap(\.cards).contains(where: { $0.id == sameSuffixID }))
        XCTAssertFalse(json.contains("4111111111111111"))
        XCTAssertFalse(json.contains("4000000000061111"))
        XCTAssertFalse(json.contains("09/29"))
        XCTAssertFalse(json.contains("123"))
        XCTAssertFalse(json.contains("\"cvv\""))
        XCTAssertFalse(json.contains("\"expiry\""))
        XCTAssertEqual(
            try CardDuplicateAudit.makeReport(cards: cards, checkedAt: checkedAt) { cardID in
                try repository.getCredentials(cardID: cardID)
            },
            report
        )
    }

    func testDuplicateCheckFailsClosedWhenMatchingCandidateCredentialsAreUnavailable() throws {
        let (model, _, store) = try makeModel()
        let existingID = try model.addCard(input("4111111111111111", nickname: "Existing"))
        try store.delete(cardID: existingID)

        XCTAssertThrowsError(try model.addCard(input("4111111111111111", nickname: "Copy"))) { error in
            XCTAssertEqual(
                error as? VaultError,
                .validation("Couldn’t verify saved cards for duplicates. Try again before saving.")
            )
        }
        XCTAssertEqual(model.cards.count, 1)
    }

    private func makeModel(ids: [String] = []) throws -> (AppModel, SwiftDataCardRepository, FakeCredentialStore) {
        let container = try ModelContainerFactory.makeInMemory()
        let store = FakeCredentialStore()
        var remainingIDs = ids
        let repository = SwiftDataCardRepository(
            context: ModelContext(container),
            credentialStore: store,
            uuid: {
                guard !remainingIDs.isEmpty else { return UUID().uuidString }
                return remainingIDs.removeFirst()
            }
        )
        let environment = AppEnvironment(
            cardRepository: repository,
            settingsRepository: InMemorySettingsRepository(),
            biometricService: AlwaysAllowAuthenticationService(),
            notificationService: NoopNotificationService(),
            scanner: StaticCardScanner()
        )
        return (AppModel(environment: environment), repository, store)
    }

    private func input(_ cardNumber: String, nickname: String) -> CardInput {
        CardInput(cardNumber: cardNumber, expiry: "09/29", cvv: "123", nickname: nickname)
    }
}
