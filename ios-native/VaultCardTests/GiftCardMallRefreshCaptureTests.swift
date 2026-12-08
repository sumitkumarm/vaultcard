import Foundation
import XCTest
@testable import VaultCard

final class GiftCardMallRefreshCaptureTests: XCTestCase {
    private let trustedURL = URL(string: "https://www.mycardwallet.com/chs/mygift/")!

    func testTransactionsBeforeZeroBalanceAreDeliveredWhenSummaryArrives() throws {
        var capture = GiftCardMallRefreshCapture()

        guard case .waitingForSummary(1)? = try capture.receive(transactionMessage("Coffee", amount: -4.25), sourceURL: trustedURL) else {
            return XCTFail("Expected transaction row to wait for the balance summary")
        }

        guard case let .summary(summary, transactions)? = try capture.receive(zeroBalanceMessage(), sourceURL: trustedURL) else {
            return XCTFail("Expected summary capture to flush buffered transactions")
        }
        XCTAssertEqual(summary.balance, 0)
        XCTAssertEqual(transactions.count, 1)
        XCTAssertEqual(transactions.first?.description, "Coffee")
        XCTAssertEqual(transactions.first?.amount, -4.25)
    }

    func testBalanceFirstThenTransactionsAreDeliveredNormally() throws {
        var capture = GiftCardMallRefreshCapture()

        guard case let .summary(summary, buffered)? = try capture.receive(zeroBalanceMessage(), sourceURL: trustedURL) else {
            return XCTFail("Expected a summary event")
        }
        XCTAssertEqual(summary.balance, 0)
        XCTAssertTrue(buffered.isEmpty)

        guard case let .transactions(transactions)? = try capture.receive(transactionMessage("Market", amount: -8), sourceURL: trustedURL) else {
            return XCTFail("Expected transaction event after summary")
        }
        XCTAssertEqual(transactions.map(\.description), ["Market"])
    }

    func testBufferedPagesPreserveLegitimateRepeatedRows() throws {
        var capture = GiftCardMallRefreshCapture()
        let repeatedRows = transactionMessage("Market", amount: -6, count: 2)
        let overlappingPage = transactionMessage("Market", amount: -6, count: 1, extraDescription: "Cafe")

        guard case .waitingForSummary(2)? = try capture.receive(repeatedRows, sourceURL: trustedURL) else {
            return XCTFail("Expected first page to be buffered")
        }
        guard case .waitingForSummary(3)? = try capture.receive(overlappingPage, sourceURL: trustedURL) else {
            return XCTFail("Expected overlapping page to preserve two identical purchases and add Cafe")
        }
        guard case let .summary(_, transactions)? = try capture.receive(zeroBalanceMessage(), sourceURL: trustedURL) else {
            return XCTFail("Expected summary event")
        }

        XCTAssertEqual(transactions.count, 3)
        XCTAssertEqual(transactions.filter { $0.description == "Market" }.count, 2)
        XCTAssertEqual(transactions.filter { $0.description == "Cafe" }.count, 1)
    }

    func testResetPreventsBufferedRowsFromCrossingSessions() throws {
        var capture = GiftCardMallRefreshCapture()
        guard case .waitingForSummary(1)? = try capture.receive(transactionMessage("Old session", amount: -1), sourceURL: trustedURL) else {
            return XCTFail("Expected first session row to be buffered")
        }

        capture.reset()
        guard case let .summary(_, transactions)? = try capture.receive(zeroBalanceMessage(), sourceURL: trustedURL) else {
            return XCTFail("Expected next session summary")
        }
        XCTAssertTrue(transactions.isEmpty)
    }

    func testUntrustedTransactionPayloadIsNotBuffered() throws {
        var capture = GiftCardMallRefreshCapture()
        let untrustedURL = URL(string: "https://example.com/")!

        XCTAssertNil(try capture.receive(transactionMessage("Untrusted", amount: -2), sourceURL: untrustedURL))
        guard case let .summary(_, transactions)? = try capture.receive(zeroBalanceMessage(), sourceURL: trustedURL) else {
            return XCTFail("Expected summary event")
        }
        XCTAssertTrue(transactions.isEmpty)
    }

    private func zeroBalanceMessage() -> [String: Any] {
        [
            "namespace": GiftCardMallBridge.handlerName,
            "parserVersion": GiftCardMallBridge.parserVersion,
            "kind": "domBalance",
            "source": "availableBalanceSummary",
            "pageHost": "www.mycardwallet.com",
            "balance": 0
        ]
    }

    private func transactionMessage(
        _ description: String,
        amount: Double,
        count: Int = 1,
        extraDescription: String? = nil
    ) -> [String: Any] {
        let rows = (0..<count).map { _ in
            """
            {"transactionDate":"2026-08-30T17:30:00Z","amount":\(amount),"merchantDescription":"\(description)"}
            """
        } + (extraDescription.map { extra in
            ["""
            {"transactionDate":"2026-08-30T17:30:00Z","amount":-3,"merchantDescription":"\(extra)"}
            """]
        } ?? [])

        return [
            "namespace": GiftCardMallBridge.handlerName,
            "parserVersion": GiftCardMallBridge.parserVersion,
            "kind": "networkCapture",
            "pageHost": "www.mycardwallet.com",
            "url": "/api/card/getCardTransactions",
            "responseBody": "{\"success\":true,\"result\":{\"transactions\":[\(rows.joined(separator: ","))]}}",
            "status": 200
        ]
    }
}
