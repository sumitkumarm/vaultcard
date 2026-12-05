import SwiftData
import XCTest
@testable import VaultCard

@MainActor
final class CardCredentialEditTests: XCTestCase {
    func testEditUpdatesMetadataAndInvalidatesFreshnessWithoutLosingHistoryOrPIN() throws {
        let (model, repository) = try makeModel()
        let id = try model.addCard(CardInput(cardNumber: "4111111111111111", expiry: "09/29", cvv: "123", pin: "4567", nickname: "Travel"))
        let transaction = CardTransaction(date: Date(), description: "Purchase", amount: -12)
        try repository.applyBalanceResult(cardID: id, result: BalanceResult(balance: 38, transactions: [transaction], fetchedAt: Date()))
        try repository.archiveCard(id: id)
        model.reloadCards()
        let before = try XCTUnwrap(repository.getCard(id: id))
        XCTAssertEqual(before.balanceFreshness(), .upToDate)

        try model.saveEditedCredentials(cardID: id, cardNumber: "5555 5555 5555 4444", expiry: "10/30", cvv: "987")
        let saved = try XCTUnwrap(model.cards.first { $0.id == id })
        XCTAssertEqual(saved.last4, "4444")
        XCTAssertEqual(saved.network, .mastercard)
        XCTAssertEqual(saved.expiry, "10/30")
        XCTAssertEqual(saved.credentialVersion, before.credentialVersion + 1)
        XCTAssertEqual(saved.balanceFreshness(), .needsRefresh)
        XCTAssertNil(saved.refreshBlockedUntil)
        XCTAssertEqual(saved.balance, 38)
        XCTAssertEqual(saved.transactions, [transaction])
        XCTAssertEqual(saved.nickname, "Travel")
        XCTAssertEqual(saved.archivedAt, before.archivedAt)
        XCTAssertEqual(try repository.getCredentials(cardID: id), CardCredentials(cardNumber: "5555555555554444", expiry: "10/30", cvv: "987", pin: "4567"))
    }

    func testInvalidAndUnchangedEditsLeaveSavedCardUntouched() throws {
        let (model, repository) = try makeModel()
        let id = try model.addCard(CardInput(cardNumber: "4111111111111111", expiry: "09/29", cvv: "123"))
        try repository.applyBalanceResult(cardID: id, result: BalanceResult(balance: 50, transactions: [], fetchedAt: Date()))
        let before = try XCTUnwrap(repository.getCard(id: id))
        for values in [("123", "09/29", "123"), ("4111111111111111", "13/30", "123"), ("4111111111111111", "09/29", "12")] {
            XCTAssertThrowsError(try model.saveEditedCredentials(cardID: id, cardNumber: values.0, expiry: values.1, cvv: values.2))
            XCTAssertEqual(try repository.getCard(id: id), before)
        }
        try model.saveEditedCredentials(cardID: id, cardNumber: "4111 1111 1111 1111", expiry: "09/29", cvv: "123")
        XCTAssertEqual(try repository.getCard(id: id), before)
    }

    private func makeModel() throws -> (AppModel, SwiftDataCardRepository) {
        let container = try ModelContainerFactory.makeInMemory()
        let repository = SwiftDataCardRepository(context: ModelContext(container), credentialStore: InMemoryCredentialStore())
        let model = AppModel(environment: AppEnvironment(cardRepository: repository,
            settingsRepository: InMemorySettingsRepository(), biometricService: AlwaysAllowAuthenticationService(),
            notificationService: NoopNotificationService(), scanner: StaticCardScanner()))
        return (model, repository)
    }
}
