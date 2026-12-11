import SwiftUI

struct CardBalanceReconciliationPanel: View {
    @Environment(\.colorScheme) private var colorScheme
    let card: VaultCard

    var body: some View {
        switch CardBalanceReconciliation.evaluate(card) {
        case let .mismatch(expected, reported, difference):
            VaultSurface {
                VStack(alignment: .leading, spacing: 12) {
                    Label("Balance mismatch", systemImage: "exclamationmark.triangle.fill")
                        .font(.headline)
                        .foregroundStyle(colorScheme == .dark ? VaultTheme.warning : Color(red: 0.58, green: 0.32, blue: 0))
                    VStack(spacing: 8) {
                        LabeledContent("Reported balance", value: reported.formatted(.currency(code: "USD")))
                        LabeledContent("Saved transaction total", value: expected.formatted(.currency(code: "USD")))
                        LabeledContent("Difference", value: signedCurrency(difference))
                    }
                    .font(.subheadline)
                    Text("The reported balance is \(abs(difference).formatted(.currency(code: "USD"))) \(difference > 0 ? "higher" : "lower") than the saved transaction total.")
                        .font(.caption)
                    Text("Includes all saved loads, refunds, purchases and fees. Missing history or a stale balance can cause a difference. Check Balance to refresh this card.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityIdentifier("detail.balance-mismatch")
        case .matched:
            Label("Balance matches saved transactions", systemImage: "checkmark.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("detail.balance-matched")
        case .unavailable:
            Label(unavailableMessage, systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("detail.balance-unavailable")
        }
    }

    private var unavailableMessage: String {
        if card.balance == nil { return "Check Balance to compare it with saved transactions." }
        if card.transactions.isEmpty { return "No saved transactions to verify this balance." }
        return "This balance could not be compared with the saved transaction amounts."
    }

    private func signedCurrency(_ amount: Double) -> String {
        "\(amount > 0 ? "+" : "−")\(abs(amount).formatted(.currency(code: "USD")))"
    }
}
