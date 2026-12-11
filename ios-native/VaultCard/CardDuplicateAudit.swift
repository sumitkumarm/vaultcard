import Foundation

struct DuplicateCardAuditReport: Codable, Equatable {
    struct Card: Codable, Equatable, Identifiable {
        let id: String
        let name: String
        let last4: String
        let isArchived: Bool
    }

    struct Group: Codable, Equatable, Identifiable {
        let cards: [Card]

        var id: String { cards.first?.id ?? "" }
    }

    let checkedAt: Date
    let cardCount: Int
    let groups: [Group]
}

enum CardDuplicateAudit {
    static let maximumReportSize = 1_000_000

    static func makeReport(
        cards: [VaultCard],
        checkedAt: Date = Date(),
        credentialsForCard: (String) throws -> CardCredentials
    ) throws -> DuplicateCardAuditReport {
        var cardsByNumber: [String: [DuplicateCardAuditReport.Card]] = [:]

        for card in cards.sorted(by: { $0.id < $1.id }) {
            let number = CardRules.digitsOnly(try credentialsForCard(card.id).cardNumber)
            guard !number.isEmpty else { throw VaultError.credentialUnavailable }
            let safeCard = DuplicateCardAuditReport.Card(
                id: card.id,
                name: card.displayName,
                last4: String(number.suffix(4)),
                isArchived: card.isArchived
            )
            cardsByNumber[number, default: []].append(safeCard)
        }

        let groups = cardsByNumber.values
            .filter { $0.count > 1 }
            .map { DuplicateCardAuditReport.Group(cards: $0.sorted { $0.id < $1.id }) }
            .sorted { $0.id < $1.id }

        return DuplicateCardAuditReport(checkedAt: checkedAt, cardCount: cards.count, groups: groups)
    }

    static func encodedReport(_ report: DuplicateCardAuditReport) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(report)
        guard data.count <= maximumReportSize else { throw CardDuplicateAuditError.reportTooLarge }
        return data
    }

    @discardableResult
    static func writeLatest(
        _ report: DuplicateCardAuditReport,
        fileManager: FileManager = .default
    ) throws -> URL {
        guard let cachesURL = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            throw CardDuplicateAuditError.cachesUnavailable
        }
        let directoryURL = cachesURL.appendingPathComponent("DuplicateAudit", isDirectory: true)
        let reportURL = directoryURL.appendingPathComponent("latest.json", isDirectory: false)
        let data = try encodedReport(report)

        try fileManager.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
        try data.write(to: reportURL, options: .atomic)
        do {
            try fileManager.setAttributes(
                [.protectionKey: FileProtectionType.complete],
                ofItemAtPath: reportURL.path
            )
        } catch {
            try? fileManager.removeItem(at: reportURL)
            throw error
        }
        return reportURL
    }
}

enum CardDuplicateAuditError: Error, LocalizedError {
    case cachesUnavailable
    case reportTooLarge

    var errorDescription: String? {
        switch self {
        case .cachesUnavailable:
            return "Duplicate audit storage is unavailable."
        case .reportTooLarge:
            return "The duplicate audit report exceeds its size limit."
        }
    }
}
