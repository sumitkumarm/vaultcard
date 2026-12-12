import Foundation

enum CardBalanceReconciliation: Equatable {
    case unavailable
    case matched
    case mismatch(expected: Double, reported: Double, difference: Double)

    static func evaluate(_ card: VaultCard) -> Self {
        guard let balance = card.balance,
              let reported = currencyAmount(balance) else {
            return .unavailable
        }

        guard !card.transactions.isEmpty else {
            guard reported != .zero else { return .unavailable }
            return mismatch(expected: .zero, reported: reported)
        }

        var expected = Decimal.zero
        for transaction in card.transactions {
            guard let amount = currencyAmount(transaction.amount),
                  let total = adding(expected, amount) else {
                return .unavailable
            }
            expected = total
        }

        let difference: Decimal
        if let delta = subtracting(reported, expected) {
            difference = delta
        } else {
            return .unavailable
        }

        guard difference != .zero else { return .matched }
        return mismatch(expected: expected, reported: reported, difference: difference)
    }

    var isMismatch: Bool {
        if case .mismatch = self { return true }
        return false
    }

    private static func currencyAmount(_ value: Double) -> Decimal? {
        guard value.isFinite,
              var decimal = Decimal(string: value.description, locale: Locale(identifier: "en_US_POSIX")),
              !decimal.isNaN else {
            return nil
        }

        var rounded = Decimal.zero
        NSDecimalRound(&rounded, &decimal, 2, .plain)
        return rounded.isNaN ? nil : rounded
    }

    private static func adding(_ lhs: Decimal, _ rhs: Decimal) -> Decimal? {
        var result = Decimal.zero
        var left = lhs
        var right = rhs
        guard NSDecimalAdd(&result, &left, &right, .plain) == .noError,
              !result.isNaN else {
            return nil
        }
        return result
    }

    private static func subtracting(_ lhs: Decimal, _ rhs: Decimal) -> Decimal? {
        var result = Decimal.zero
        var left = lhs
        var right = rhs
        guard NSDecimalSubtract(&result, &left, &right, .plain) == .noError,
              !result.isNaN else {
            return nil
        }
        return result
    }

    private static func mismatch(expected: Decimal, reported: Decimal) -> Self {
        guard let difference = subtracting(reported, expected) else { return .unavailable }
        return mismatch(expected: expected, reported: reported, difference: difference)
    }

    private static func mismatch(expected: Decimal, reported: Decimal, difference: Decimal) -> Self {
        guard let expectedValue = Double(NSDecimalNumber(decimal: expected).stringValue),
              let reportedValue = Double(NSDecimalNumber(decimal: reported).stringValue),
              let differenceValue = Double(NSDecimalNumber(decimal: difference).stringValue),
              expectedValue.isFinite, reportedValue.isFinite, differenceValue.isFinite else {
            return .unavailable
        }
        return .mismatch(expected: expectedValue, reported: reportedValue, difference: differenceValue)
    }
}

extension VaultCard {
    func needsAttention(at date: Date = Date(), refreshAfterDays: Int = 7) -> Bool {
        balanceFreshness(at: date, refreshAfterDays: refreshAfterDays) == .needsRefresh
            || CardBalanceReconciliation.evaluate(self).isMismatch
    }
}
