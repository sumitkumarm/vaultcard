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
