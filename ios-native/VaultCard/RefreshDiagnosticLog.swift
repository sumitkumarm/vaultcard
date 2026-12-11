import Foundation

@MainActor
enum RefreshDiagnosticLog {
    static let started = "started"
    static let transactionsTabSelected = "transactions_tab_selected"
    static let bridgeCaptureFailed = "bridge_capture_failed"
    static let transactionResponseReceived = "transaction_response_received"
    static let transactionResponseRejected = "transaction_response_rejected"
    static let balanceSaved = "balance_saved"
    static let saveFailed = "save_failed"
    static let bufferedTransactionsSaved = "buffered_transactions_saved"
    static let transactionsBuffered = "transactions_buffered"
    static let emptyTransactionResponse = "empty_transaction_response"
    static let transactionsSaved = "transactions_saved"
    static let transactionParseFailed = "transaction_parse_failed"
    static let navigationFailed = "navigation_failed"

    private static let maximumEvents = 200
    private static let allowedEvents: Set<String> = [
        started,
        transactionsTabSelected,
        bridgeCaptureFailed,
        transactionResponseReceived,
        transactionResponseRejected,
        balanceSaved,
        saveFailed,
        bufferedTransactionsSaved,
        transactionsBuffered,
        emptyTransactionResponse,
        transactionsSaved,
        transactionParseFailed,
        navigationFailed
    ]

    private struct Entry: Encodable {
        let timestamp: String
        let cardID: UUID
        let sessionID: UUID
        let event: String
        let rowCount: Int?
        let status: Int?
    }

    static func record(
        cardID: String,
        sessionID: UUID,
        event: String,
        rowCount: Int? = nil,
        status: Int? = nil
    ) {
        record(
            cardID: cardID,
            sessionID: sessionID,
            event: event,
            rowCount: rowCount,
            status: status,
            destinationURL: nil
        )
    }

    static func record(
        cardID: String,
        sessionID: UUID,
        event: String,
        rowCount: Int? = nil,
        status: Int? = nil,
        destinationURL: URL?
    ) {
        guard let cardUUID = UUID(uuidString: cardID), allowedEvents.contains(event) else { return }

        let entry = Entry(
            timestamp: ISO8601DateFormatter().string(from: Date()),
            cardID: cardUUID,
            sessionID: sessionID,
            event: event,
            rowCount: rowCount.map { max(0, $0) },
            status: status
        )
        guard let line = try? JSONEncoder().encode(entry) else { return }

        do {
            let url = try destinationURL ?? diagnosticsFileURL()
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.complete]
            )
            var lines = (try? Data(contentsOf: url))?
                .split(separator: 0x0A)
                .suffix(maximumEvents - 1)
                .map { Data($0) } ?? []
            lines.append(line)
            var contents = Data()
            for item in lines {
                contents.append(item)
                contents.append(0x0A)
            }
            try contents.write(to: url, options: [.atomic, .completeFileProtection])
        } catch {
            // Diagnostics are best-effort and must never interrupt a balance check.
        }
    }

    private static func diagnosticsFileURL() throws -> URL {
        let caches = try FileManager.default.url(
            for: .cachesDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let directory = caches.appendingPathComponent("RefreshDiagnostics", isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
        return directory.appendingPathComponent("events.jsonl", isDirectory: false)
    }
}
