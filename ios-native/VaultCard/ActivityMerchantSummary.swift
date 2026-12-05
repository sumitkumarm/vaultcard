import Foundation

struct ActivityMerchantTransaction: Equatable {
    let description: String
    let amount: Double
    let isInitialLoad: Bool

    init(description: String, amount: Double, isInitialLoad: Bool = false) {
        self.description = description
        self.amount = amount
        self.isInitialLoad = isInitialLoad
    }
}

struct ActivityMerchantSummary: Identifiable, Equatable {
    let key: String
    let name: String
    let spend: Double

    var id: String { key }

    static func normalizedName(_ description: String) -> String {
        description.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func normalizedKey(_ name: String) -> String {
        normalizedName(name).folding(options: [.caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    static func ranked(
        from transactions: [ActivityMerchantTransaction],
        limit: Int = 10
    ) -> [ActivityMerchantSummary] {
        guard limit > 0 else { return [] }

        struct Aggregate {
            var spend = 0.0
            var displayNames = Set<String>()
        }

        var aggregates: [String: Aggregate] = [:]
        for transaction in transactions {
            guard transaction.amount.isFinite,
                  transaction.amount < 0,
                  !transaction.isInitialLoad
            else { continue }

            let name = normalizedName(transaction.description)
            guard !name.isEmpty else { continue }
            let key = normalizedKey(name)
            guard !key.isEmpty else { continue }

            var aggregate = aggregates[key, default: Aggregate()]
            aggregate.spend = min(aggregate.spend + -transaction.amount, Double.greatestFiniteMagnitude)
            aggregate.displayNames.insert(name)
            aggregates[key] = aggregate
        }

        return aggregates.map { key, aggregate in
            ActivityMerchantSummary(
                key: key,
                name: aggregate.displayNames.min() ?? key,
                spend: aggregate.spend
            )
        }
        .sorted { lhs, rhs in
            if lhs.spend != rhs.spend { return lhs.spend > rhs.spend }
            return lhs.key < rhs.key
        }
        .prefix(limit)
        .map { $0 }
    }
}
