import SwiftUI

struct DuplicateAuditPresentation: Identifiable {
    let id = UUID()
    let report: DuplicateCardAuditReport
}

struct DuplicateCardAuditView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let report: DuplicateCardAuditReport

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label(report.groups.isEmpty ? "No duplicate cards found" : "Potential duplicate cards found",
                          systemImage: report.groups.isEmpty ? "checkmark.shield" : "rectangle.on.rectangle")
                        .accessibilityIdentifier("duplicates.result")
                    Text("Checked \(report.cardCount) active and archived cards by their full card numbers on this device.")
                        .foregroundStyle(.secondary)
                    Text(report.checkedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(report.groups.enumerated()), id: \.offset) { index, group in
                    Section("Matching cards \(index + 1)") {
                        ForEach(group.cards, id: \.id) { card in
                            Button {
                                dismiss()
                                model.routePath.append(.detail(card.id))
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(card.name).foregroundStyle(.primary)
                                        Text("•••• \(card.last4) · \(card.isArchived ? "Archived" : "Active")")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                                }
                            }
                            .accessibilityIdentifier("duplicates.card.\(card.id)")
                        }
                    }
                }
                Section {
                    Text("This check does not remove cards or transaction history. Review matching cards before deleting any copy. New additions and number edits are checked automatically.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Duplicate Card Check")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
