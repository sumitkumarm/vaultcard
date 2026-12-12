import Foundation

struct DuplicateCardReviewSnapshot {
    let checkedAt: Date
    let cardCount: Int
    let groups: [DuplicateCardReviewGroup]

    private let knownCardIDs: Set<String>
    private let cardIDsInGroups: Set<String>
    private let safeKeepersBySourceID: [String: Set<String>]
    private let rejectionReasonByPair: [String: String]
    private let rankingByID: [String: CardRank]

    fileprivate init(
        checkedAt: Date,
        cardCount: Int,
        groups: [DuplicateCardReviewGroup],
        knownCardIDs: Set<String>,
        cardIDsInGroups: Set<String>,
        safeKeepersBySourceID: [String: Set<String>],
        rejectionReasonByPair: [String: String],
        rankingByID: [String: CardRank]
    ) {
        self.checkedAt = checkedAt
        self.cardCount = cardCount
        self.groups = groups
        self.knownCardIDs = knownCardIDs
        self.cardIDsInGroups = cardIDsInGroups
        self.safeKeepersBySourceID = safeKeepersBySourceID
        self.rejectionReasonByPair = rejectionReasonByPair
        self.rankingByID = rankingByID
    }

    func assessDeletion(_ ids: Set<String>) -> DuplicateDeletionAssessment {
        guard ids.isSubset(of: knownCardIDs) else {
            return .blocked("One or more selected cards aren’t in this review.")
        }
        guard ids.isSubset(of: cardIDsInGroups) else {
            return .blocked("Only cards in duplicate groups can be removed from this review.")
        }
        guard !ids.isEmpty else {
            return DuplicateDeletionAssessment(isAllowed: true, reason: "No cards selected for removal.", keepersByDeletedID: [:])
        }

        var keepers: [String: String] = [:]
        for group in groups {
            let deleted = group.cards.filter { ids.contains($0.id) }
            guard !deleted.isEmpty else { continue }
            let remaining = group.cards.filter { !ids.contains($0.id) }
            guard !remaining.isEmpty else {
                return .blocked("Keep at least one copy of each duplicate card.")
            }

            let candidates = remaining.filter { candidate in
                deleted.allSatisfy { source in
                    safeKeepersBySourceID[source.id]?.contains(candidate.id) == true
                }
            }.sorted { isPreferredKeeper($0.id, over: $1.id, ranks: rankingByID) }

            guard let keeper = candidates.first else {
                var reasons = Set<String>()
                for source in deleted {
                    for candidate in remaining where safeKeepersBySourceID[source.id]?.contains(candidate.id) != true {
                        if let reason = rejectionReasonByPair[pairKey(source.id, candidate.id)] {
                            reasons.insert(reason)
                        }
                    }
                }
                let detail = reasons.sorted().joined(separator: "; ")
                let message = detail.isEmpty
                    ? "No remaining copy can safely replace every selected card."
                    : "No remaining copy can safely replace every selected card: \(detail)"
                return .blocked(message)
            }
            for card in deleted { keepers[card.id] = keeper.id }
        }

        return DuplicateDeletionAssessment(
            isAllowed: true,
            reason: "A safe remaining copy preserves the selected cards’ credentials and stored data.",
            keepersByDeletedID: keepers
        )
    }
}

struct DuplicateCardReviewGroup: Identifiable {
    let id: String
    let maskedNumber: String
    let cards: [DuplicateReviewCard]
    let credentialsSummary: String
    let historySummary: String
    let recommendedKeepID: String?
    let transactions: [DuplicateReviewTransaction]
}

struct DuplicateReviewCard: Identifiable {
    let id: String
    let name: String
    let last4: String
    let maskedNumber: String
    let expiry: String
    let isArchived: Bool
    let balance: Double?
    let lastFetchedAt: Date?
    let fetchFailureCount: Int
    let transactionCount: Int
    let cvvPresent: Bool
}

struct DuplicateReviewTransaction: Identifiable {
    let id: String
    let transaction: CardTransaction
    let countsByCardID: [String: Int]
}

struct DuplicateDeletionAssessment {
    let isAllowed: Bool
    let reason: String
    let keepersByDeletedID: [String: String]

    fileprivate static func blocked(_ reason: String) -> Self {
        Self(isAllowed: false, reason: reason, keepersByDeletedID: [:])
    }
}

private struct CardRank {
    let lastFetchedAt: Date?
    let addedAt: Date
}

private struct ReviewHistoryKey: Hashable {
    let date: Date
    let normalizedDescription: String
    let amountBits: UInt64
}

private struct ReviewCredential {
    let expiryDigits: String
    let cvvDigits: String
    let pinDigits: String
}

private struct SafeCardRecord {
    let card: VaultCard
    let credential: ReviewCredential
}

private struct PairReview {
    let isAllowed: Bool
    let reason: String?
}

enum DuplicateCardReview {
    static func transactionsMatch(_ lhs: CardTransaction, _ rhs: CardTransaction) -> Bool {
        historyKey(lhs) == historyKey(rhs)
    }

    static func make(
        cards: [VaultCard],
        credentialsForCard: (String) throws -> CardCredentials,
        refreshAfterDays: Int = 7,
        now: Date = Date()
    ) throws -> DuplicateCardReviewSnapshot {
        var recordsByNumber: [String: [SafeCardRecord]] = [:]
        var rankingByID: [String: CardRank] = [:]

        for card in cards.sorted(by: { $0.id < $1.id }) {
            let credentials = try credentialsForCard(card.id)
            let number = CardRules.digitsOnly(credentials.cardNumber)
            guard !number.isEmpty else { throw VaultError.credentialUnavailable }
            let safeCredential = ReviewCredential(
                expiryDigits: CardRules.digitsOnly(credentials.expiry),
                cvvDigits: credentials.cvv.trimmingCharacters(in: .whitespacesAndNewlines),
                pinDigits: credentials.pin.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            recordsByNumber[number, default: []].append(SafeCardRecord(card: card, credential: safeCredential))
            rankingByID[card.id] = CardRank(lastFetchedAt: card.lastFetchedAt, addedAt: card.addedAt)
        }

        var safeKeepersBySourceID: [String: Set<String>] = [:]
        var rejectionReasonByPair: [String: String] = [:]
        var reviewedGroups: [(group: DuplicateCardReviewGroup, records: [SafeCardRecord])] = []

        for (number, unsortedRecords) in recordsByNumber where unsortedRecords.count > 1 {
            let records = unsortedRecords.sorted { $0.card.id < $1.card.id }
            for source in records {
                for keeper in records where source.card.id != keeper.card.id {
                    let review = compare(source: source, keeper: keeper, refreshAfterDays: refreshAfterDays, now: now)
                    if review.isAllowed {
                        safeKeepersBySourceID[source.card.id, default: []].insert(keeper.card.id)
                    } else if let reason = review.reason {
                        rejectionReasonByPair[pairKey(source.card.id, keeper.card.id)] = reason
                    }
                }
            }

            let recommendation = records
                .filter { candidate in
                    records.allSatisfy { source in
                        source.card.id == candidate.card.id || safeKeepersBySourceID[source.card.id]?.contains(candidate.card.id) == true
                    }
                }
                .sorted { isPreferredKeeper($0.card.id, over: $1.card.id, ranks: rankingByID) }
                .first?.card.id
            let orderedRecords = records.sorted { left, right in
                if left.card.id == recommendation { return right.card.id != recommendation }
                if right.card.id == recommendation { return false }
                return left.card.id < right.card.id
            }
            let rows = orderedRecords.map { record in
                DuplicateReviewCard(
                    id: record.card.id,
                    name: record.card.displayName,
                    last4: String(number.suffix(4)),
                    maskedNumber: mask(number),
                    expiry: record.card.expiry,
                    isArchived: record.card.isArchived,
                    balance: record.card.balance,
                    lastFetchedAt: record.card.lastFetchedAt,
                    fetchFailureCount: record.card.fetchFailureCount,
                    transactionCount: record.card.transactions.count,
                    cvvPresent: !record.credential.cvvDigits.isEmpty
                )
            }
            let transactionUnion = makeTransactionUnion(records)
            let credentialsSummary = summarizeCredentials(records)
            let historySummary = historiesAreIdentical(records)
                ? "Transaction histories match"
                : "Transaction histories differ"
            let group = DuplicateCardReviewGroup(
                id: records[0].card.id,
                maskedNumber: mask(number),
                cards: rows,
                credentialsSummary: credentialsSummary,
                historySummary: historySummary,
                recommendedKeepID: recommendation,
                transactions: transactionUnion
            )
            reviewedGroups.append((group, records))
        }

        let groups = reviewedGroups.map(\.group).sorted { $0.id < $1.id }
        return DuplicateCardReviewSnapshot(
            checkedAt: now,
            cardCount: cards.count,
            groups: groups,
            knownCardIDs: Set(cards.map(\.id)),
            cardIDsInGroups: Set(reviewedGroups.flatMap { $0.records.map { $0.card.id } }),
            safeKeepersBySourceID: safeKeepersBySourceID,
            rejectionReasonByPair: rejectionReasonByPair,
            rankingByID: rankingByID
        )
    }

    private static func compare(
        source: SafeCardRecord,
        keeper: SafeCardRecord,
        refreshAfterDays: Int,
        now: Date
    ) -> PairReview {
        guard !source.credential.expiryDigits.isEmpty,
              source.credential.expiryDigits == keeper.credential.expiryDigits else {
            return PairReview(isAllowed: false, reason: "Expiry is missing or differs.")
        }
        guard retained(source.credential.cvvDigits, by: keeper.credential.cvvDigits),
              retained(source.credential.pinDigits, by: keeper.credential.pinDigits) else {
            return PairReview(isAllowed: false, reason: "CVV or PIN is missing or differs.")
        }
        guard (source.card.transactions + keeper.card.transactions).allSatisfy({ $0.amount.isFinite }) else {
            return PairReview(isAllowed: false, reason: "Transaction history contains an invalid amount.")
        }
        guard historyCounts(for: keeper.card.transactions).isSuperset(of: historyCounts(for: source.card.transactions)) else {
            return PairReview(isAllowed: false, reason: "Transaction history is not fully retained.")
        }

        let hasStoredData = source.card.balance != nil || !source.card.transactions.isEmpty || source.card.lastFetchedAt != nil
        if hasStoredData {
            guard let balance = keeper.card.balance, balance.isFinite,
                  let fetchedAt = keeper.card.lastFetchedAt,
                  keeper.card.balanceFreshness(at: now, refreshAfterDays: refreshAfterDays) == .upToDate else {
                return PairReview(isAllowed: false, reason: "Balance data is missing, invalid, stale, or has a failed refresh.")
            }
            if let sourceFetchedAt = source.card.lastFetchedAt {
                guard fetchedAt >= sourceFetchedAt else {
                    return PairReview(isAllowed: false, reason: "The remaining balance refresh is older than the selected copy.")
                }
                if fetchedAt == sourceFetchedAt && keeper.card.balance != source.card.balance {
                    return PairReview(isAllowed: false, reason: "Matching refresh dates have different balances.")
                }
            }
        }
        return PairReview(isAllowed: true, reason: nil)
    }

    private static func retained(_ source: String, by keeper: String) -> Bool {
        source.isEmpty || source == keeper
    }

    private static func historyCounts(for transactions: [CardTransaction]) -> [ReviewHistoryKey: Int] {
        transactions.reduce(into: [:]) { counts, transaction in
            counts[historyKey(transaction), default: 0] += 1
        }
    }

    private static func historyKey(_ transaction: CardTransaction) -> ReviewHistoryKey {
        let normalizedDescription = transaction.description
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .lowercased()
        return ReviewHistoryKey(
            date: transaction.date,
            normalizedDescription: normalizedDescription,
            amountBits: transaction.amount.bitPattern
        )
    }

    private static func historiesAreIdentical(_ records: [SafeCardRecord]) -> Bool {
        guard let first = records.first else { return true }
        let expected = historyCounts(for: first.card.transactions)
        return records.dropFirst().allSatisfy { historyCounts(for: $0.card.transactions) == expected }
    }

    private static func summarizeCredentials(_ records: [SafeCardRecord]) -> String {
        guard !records.isEmpty else { return "Credentials unavailable" }
        let values = records.map(\.credential)
        func summary(_ label: String, _ entries: [String]) -> String {
            if entries.allSatisfy({ $0.isEmpty }) { return "\(label) not saved" }
            if entries.contains(where: { $0.isEmpty }) { return "\(label) missing on a copy" }
            return Set(entries).count == 1 ? "\(label) matches" : "\(label) differs"
        }
        return [summary("Expiry", values.map(\.expiryDigits)),
                summary("CVV", values.map(\.cvvDigits)),
                summary("PIN", values.map(\.pinDigits))].joined(separator: " · ")
    }

    private static func makeTransactionUnion(_ records: [SafeCardRecord]) -> [DuplicateReviewTransaction] {
        var exemplars: [ReviewHistoryKey: CardTransaction] = [:]
        var counts: [ReviewHistoryKey: [String: Int]] = [:]
        for record in records {
            for transaction in record.card.transactions {
                let key = historyKey(transaction)
                exemplars[key] = exemplars[key] ?? transaction
                counts[key, default: [:]][record.card.id, default: 0] += 1
            }
        }
        let sortedKeys = exemplars.keys.sorted {
            if $0.date != $1.date { return $0.date < $1.date }
            if $0.normalizedDescription != $1.normalizedDescription { return $0.normalizedDescription < $1.normalizedDescription }
            return $0.amountBits < $1.amountBits
        }
        return sortedKeys.enumerated().compactMap { index, key in
            guard let transaction = exemplars[key], let perCardCounts = counts[key] else { return nil }
            return DuplicateReviewTransaction(id: "history-\(index)", transaction: transaction, countsByCardID: perCardCounts)
        }
    }
}

private func mask(_ number: String) -> String {
    let prefix = String(number.prefix(4))
    let suffix = String(number.suffix(4))
    let middleCount = max(number.count - 8, 1)
    return prefix + String(repeating: "•", count: middleCount) + suffix
}

private func pairKey(_ sourceID: String, _ keeperID: String) -> String {
    sourceID + "\u{0}" + keeperID
}

private func isPreferredKeeper(_ lhsID: String, over rhsID: String, ranks: [String: CardRank]) -> Bool {
    let lhs = ranks[lhsID]
    let rhs = ranks[rhsID]
    switch (lhs?.lastFetchedAt, rhs?.lastFetchedAt) {
    case let (l?, r?) where l != r: return l > r
    case (_?, nil): return true
    case (nil, _?): return false
    default: break
    }
    if let leftAdded = lhs?.addedAt, let rightAdded = rhs?.addedAt, leftAdded != rightAdded {
        return leftAdded < rightAdded
    }
    return lhsID < rhsID
}

private extension Dictionary where Key == ReviewHistoryKey, Value == Int {
    func isSuperset(of other: Self) -> Bool {
        other.allSatisfy { self[$0.key, default: 0] >= $0.value }
    }
}
