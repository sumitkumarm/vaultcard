import SwiftUI

struct DuplicateCardAuditView: View {
    @Environment(AppModel.self) private var model
    @State private var snapshot: DuplicateCardReviewSnapshot?
    @State private var selectedCardIDs = Set<String>()
    @State private var pendingDeleteIDs = Set<String>()
    @State private var isLoading = false
    @State private var isConfirmingDelete = false
    @State private var loadError: String?
    @State private var actionError: String?
    @State private var selectionNote: String?

    private var selectedAssessment: DuplicateDeletionAssessment? {
        guard let snapshot, !selectedCardIDs.isEmpty else { return nil }
        return snapshot.assessDeletion(selectedCardIDs)
    }

    var body: some View {
        List {
            if let snapshot {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Label(snapshot.groups.isEmpty ? "No duplicate cards found" : "\(snapshot.groups.count) matching group\(snapshot.groups.count == 1 ? "" : "s")",
                              systemImage: snapshot.groups.isEmpty ? "checkmark.shield" : "rectangle.on.rectangle")
                            .font(.headline)
                            .accessibilityIdentifier("duplicates.result")
                        Text("\(snapshot.cardCount) active and archived cards checked · \(snapshot.checkedAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                        if !snapshot.groups.isEmpty {
                            HStack {
                                Button("Select suggested copies") { selectSafeCopies(in: snapshot) }
                                Spacer()
                                if !selectedCardIDs.isEmpty {
                                    Button("Clear (\(selectedCardIDs.count))") { selectedCardIDs.removeAll(); selectionNote = nil }
                                }
                            }
                            .font(.subheadline)
                            .buttonStyle(.borderless)
                            .padding(.top, 4)
                            if let selectionNote {
                                Text(selectionNote).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }

                if snapshot.groups.isEmpty {
                    Section {
                        ContentUnavailableView("No duplicates found", systemImage: "checkmark.shield",
                                               description: Text("Cards with matching numbers will appear here for review."))
                    }
                } else {
                    ForEach(Array(snapshot.groups.enumerated()), id: \.element.id) { index, group in
                        Section {
                            ForEach(group.cards) { card in
                                cardRow(card)
                                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                        Button(role: .destructive) {
                                            requestDelete([card.id])
                                        } label: {
                                            Label("Delete", systemImage: "trash")
                                        }
                                    }
                            }
                            if !group.transactions.isEmpty {
                                DisclosureGroup("Transaction coverage · \(group.transactions.count) unique") {
                                    ForEach(group.transactions) { item in
                                        VStack(alignment: .leading, spacing: 5) {
                                            HStack(alignment: .firstTextBaseline) {
                                                Text(item.transaction.description)
                                                    .font(.subheadline.weight(.medium))
                                                Spacer(minLength: 8)
                                                Text(item.transaction.amount.formatted(.currency(code: "USD")))
                                                    .font(.subheadline.monospacedDigit())
                                            }
                                            Text(item.transaction.date.formatted(date: .abbreviated, time: .omitted))
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            Text(group.cards.map { card in
                                                "\(card.name): \(item.countsByCardID[card.id, default: 0])"
                                            }.joined(separator: " · "))
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        .padding(.vertical, 4)
                                    }
                                }
                                .font(.subheadline.weight(.medium))
                            }
                        } header: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Matching cards \(index + 1)")
                                Text(group.maskedNumber)
                                    .font(.system(.caption, design: .monospaced, weight: .medium))
                                    .foregroundStyle(.primary)
                                Text(group.credentialsSummary)
                                    .font(.caption)
                                    .textCase(nil)
                                Text(group.historySummary)
                                    .font(.caption)
                                    .textCase(nil)
                            }
                        } footer: {
                            if group.recommendedKeepID == nil {
                                Text("No keeper recommended yet. Compare transaction coverage, refresh the copy you want to keep, and resolve any credential differences.")
                            }
                        }
                    }
                }
            } else if isLoading {
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Checking duplicate cards…")
                            .foregroundStyle(.secondary)
                    }
                }
            } else if let loadError {
                Section {
                    ContentUnavailableView {
                        Label("Review unavailable", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(loadError)
                    } actions: {
                        Button("Try Again", action: refresh)
                    }
                }
            } else {
                Section {
                    ProgressView("Loading duplicate review…")
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .top, spacing: 0) {
            if let assessment = selectedAssessment, !assessment.isAllowed {
                Label(assessment.reason, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(VaultTheme.danger)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.regularMaterial)
                    .accessibilityIdentifier("duplicates.selectionReason")
            }
        }
        .navigationTitle("Review Duplicates")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !selectedCardIDs.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Delete (\(selectedCardIDs.count))") {
                        requestDelete(selectedCardIDs)
                    }
                    .disabled(selectedAssessment?.isAllowed != true)
                    .accessibilityIdentifier("duplicates.deleteSelected")
                }
            }
        }
        .onAppear(perform: refresh)
        .confirmationDialog(
            "Delete selected duplicate cards?",
            isPresented: $isConfirmingDelete,
            titleVisibility: .visible
        ) {
            Button("Delete \(pendingDeleteIDs.count) Card\(pendingDeleteIDs.count == 1 ? "" : "s")", role: .destructive) {
                confirmDelete()
            }
            .accessibilityIdentifier("duplicates.confirmDelete")
            Button("Cancel", role: .cancel) { pendingDeleteIDs.removeAll() }
        } message: {
            Text(deleteConfirmationMessage)
        }
        .alert("Duplicate review", isPresented: Binding(
            get: { actionError != nil },
            set: { if !$0 { actionError = nil } }
        )) {
            Button("OK", role: .cancel) { actionError = nil }
        } message: {
            Text(actionError ?? "")
        }
    }

    private func cardRow(_ card: DuplicateReviewCard) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) {
                        Text(card.name).font(.subheadline.weight(.semibold))
                        if card.id == snapshot?.groups.first(where: { $0.cards.contains(where: { $0.id == card.id }) })?.recommendedKeepID {
                            Text("Recommended to keep")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.green)
                        }
                    }
                    Text("Expiry \(card.expiry)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(card.isArchived ? "Archived" : "Active") · \(card.cvvPresent ? "CVV saved" : "CVV not saved")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Balance: \(card.balance.map { $0.formatted(.currency(code: "USD")) } ?? "Not checked") · \(freshnessText(for: card))")
                        .font(.caption)
                    Text("\(card.transactionCount) saved transaction\(card.transactionCount == 1 ? "" : "s") · \(lastCheckedText(for: card))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            HStack {
                Button {
                    if selectedCardIDs.contains(card.id) { selectedCardIDs.remove(card.id) }
                    else { selectedCardIDs.insert(card.id) }
                    selectionNote = nil
                } label: {
                    Label(selectedCardIDs.contains(card.id) ? "Selected" : "Select",
                          systemImage: selectedCardIDs.contains(card.id) ? "checkmark.square.fill" : "square")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(selectedCardIDs.contains(card.id) ? "Deselect" : "Select") \(card.name)")
                .accessibilityIdentifier("duplicates.select.\(card.id)")
                Spacer()
                Button {
                    model.routePath.append(.detail(card.id))
                } label: {
                    Label("Details", systemImage: "chevron.right")
                        .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("View \(card.name)")
                .accessibilityIdentifier("duplicates.card.\(card.id)")
            }
        }
        .padding(.vertical, 5)
    }

    private func lastCheckedText(for card: DuplicateReviewCard) -> String {
        guard let fetchedAt = card.lastFetchedAt else { return "Never checked" }
        let dateText = fetchedAt.formatted(date: .abbreviated, time: .shortened)
        guard card.fetchFailureCount > 0 else { return "Last checked \(dateText)" }
        return "Last checked \(dateText) · \(card.fetchFailureCount) failed refreshes"
    }

    private func freshnessText(for card: DuplicateReviewCard) -> String {
        guard card.fetchFailureCount == 0, let lastFetchedAt = card.lastFetchedAt else { return "Needs refresh" }
        let refreshInterval = TimeInterval(max(1, model.settings.refreshAfterDays)) * 24 * 60 * 60
        return Date().timeIntervalSince(lastFetchedAt) < refreshInterval ? "Up to date" : "Needs refresh"
    }

    private var deleteConfirmationMessage: String {
        guard let snapshot else { return "The review will be checked again before deletion." }
        let assessment = snapshot.assessDeletion(pendingDeleteIDs)
        guard assessment.isAllowed else { return assessment.reason }
        let cards = snapshot.groups.flatMap(\.cards)
        return pendingDeleteIDs.sorted().compactMap { deletedID in
            guard let deleted = cards.first(where: { $0.id == deletedID }) else { return nil }
            let keeperID = assessment.keepersByDeletedID[deletedID]
            let keeperName = keeperID.flatMap { id in cards.first(where: { $0.id == id })?.name } ?? "a remaining copy"
            return "Delete \(deleted.name); keep \(keeperName)"
        }.joined(separator: "\n")
    }

    private func selectSafeCopies(in snapshot: DuplicateCardReviewSnapshot) {
        var candidates = Set<String>()
        var skippedGroups = 0
        for group in snapshot.groups {
            guard let keeperID = group.recommendedKeepID else {
                skippedGroups += 1
                continue
            }
            let groupCandidates = Set(group.cards.filter { $0.id != keeperID }.map(\.id))
            let combinedCandidates = candidates.union(groupCandidates)
            if snapshot.assessDeletion(combinedCandidates).isAllowed {
                candidates = combinedCandidates
            } else {
                skippedGroups += 1
            }
        }
        selectedCardIDs = candidates
        if skippedGroups > 0 {
            selectionNote = candidates.isEmpty
                ? "No copies were selected. \(skippedGroups) group\(skippedGroups == 1 ? "" : "s") has no safe recommended copy."
                : "Selected \(candidates.count) safe cop\(candidates.count == 1 ? "y" : "ies"). \(skippedGroups) group\(skippedGroups == 1 ? "" : "s") without a safe recommendation remains unselected."
        } else {
            selectionNote = "Selected \(candidates.count) safe cop\(candidates.count == 1 ? "y" : "ies"). Review before deleting."
        }
    }

    private func requestDelete(_ ids: Set<String>) {
        guard let snapshot else { return }
        let assessment = snapshot.assessDeletion(ids)
        guard assessment.isAllowed else {
            actionError = assessment.reason
            return
        }
        pendingDeleteIDs = ids
        isConfirmingDelete = true
    }

    private func confirmDelete() {
        guard let snapshot else { return }
        let ids = pendingDeleteIDs
        let assessment = snapshot.assessDeletion(ids)
        guard assessment.isAllowed else {
            isConfirmingDelete = false
            actionError = assessment.reason
            return
        }
        do {
            let updated = try model.deleteDuplicateCards(ids: ids)
            self.snapshot = updated
            selectedCardIDs.subtract(ids)
            pendingDeleteIDs.removeAll()
        } catch {
            actionError = error.localizedDescription
            refresh()
        }
    }

    private func refresh() {
        isLoading = true
        loadError = nil
        do {
            let updated = try model.makeDuplicateReview()
            snapshot = updated
            let existingIDs = Set(updated.groups.flatMap(\.cards).map(\.id))
            selectedCardIDs.formIntersection(existingIDs)
        } catch {
            snapshot = nil
            loadError = error.localizedDescription
        }
        isLoading = false
    }
}
