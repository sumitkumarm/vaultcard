import Foundation

struct GiftCardMallRefreshCapture {
    enum Event {
        case summary(GiftCardMallSummaryCapture, [CardTransaction])
        case transactions([CardTransaction])
        case waitingForSummary(Int)
    }

    private(set) var summary: GiftCardMallSummaryCapture?
    private var pendingTransactions: [CardTransaction] = []

    mutating func reset() {
        summary = nil
        pendingTransactions.removeAll()
    }

    mutating func receive(_ body: Any, sourceURL: URL?) throws -> Event? {
        if let capturedSummary = try GiftCardMallBridge.parseSummary(body, sourceURL: sourceURL) {
            summary = capturedSummary
            let bufferedTransactions = pendingTransactions
            pendingTransactions.removeAll()
            return .summary(capturedSummary, bufferedTransactions)
        }

        guard let transactions = try GiftCardMallBridge.parseTransactionRows(body, sourceURL: sourceURL) else {
            return nil
        }
        guard summary != nil else {
            pendingTransactions = TransactionRefreshPolicy.merge(
                existing: pendingTransactions,
                incoming: transactions
            )
            return .waitingForSummary(pendingTransactions.count)
        }
        return .transactions(transactions)
    }
}
