import SwiftUI

private enum ActivitySortOption: String, CaseIterable, Identifiable {
    case newest = "Newest first"
    case oldest = "Oldest first"
    case highestAmount = "Highest amount"
    case lowestAmount = "Lowest amount"

    var id: String { rawValue }
}

private enum ActivityDateRange: String, CaseIterable, Identifiable {
    case all = "All time"
    case last30Days = "Last 30 days"
    case last90Days = "Last 90 days"
    case custom = "Custom range"

    var id: String { rawValue }
}

private struct ActivityFilterConfiguration {
    var sort = ActivitySortOption.newest
    var direction = TransactionDirectionFilter.all
    var dateRange = ActivityDateRange.all
    var startDate = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
    var endDate = Date()
    var selectedCardIDs = Set<String>()
    var amountRange = TransactionAmountRange()
    var hideInitialLoads = false

    var hasFilters: Bool {
        direction != .all
            || dateRange != .all
            || !selectedCardIDs.isEmpty
            || amountRange.isActive
            || hideInitialLoads
    }

    var activeControlCount: Int {
        (dateRange == .all ? 0 : 1)
            + (selectedCardIDs.isEmpty ? 0 : 1)
            + (amountRange.isActive ? 1 : 0)
    }
}

private struct ActivityFilterPresentation: Identifiable {
    let id = UUID()
    let configuration: ActivityFilterConfiguration
}

private struct ActivityMerchantSelection: Equatable {
    let key: String
    let name: String
}

private struct ActivityMerchantPresentation: Identifiable {
    let id = UUID()
    let summaries: [ActivityMerchantSummary]
    let dateScope: String
}

private struct ActivityEntry: Identifiable {
    let id: String
    let cardID: String
    let cardName: String
    let last4: String
    let network: CardNetwork
    let isArchived: Bool
    let date: Date
    let description: String
    let amount: Double
    let transactionID: String
    let isInitialLoad: Bool
    let isInitialLoadInferred: Bool

    init(
        card: VaultCard,
        transaction: CardTransaction,
        isInitialLoad: Bool = false,
        isInitialLoadInferred: Bool = false
    ) {
        id = "\(card.id):\(transaction.id)"
        cardID = card.id
        let nickname = card.nickname?.trimmingCharacters(in: .whitespacesAndNewlines)
        cardName = nickname?.isEmpty == false ? nickname! : card.network.displayName.capitalized
        last4 = card.last4
        network = card.network
        isArchived = card.isArchived
        date = transaction.date
        description = transaction.description
        amount = transaction.amount
        transactionID = transaction.id
        self.isInitialLoad = isInitialLoad
        self.isInitialLoadInferred = isInitialLoadInferred
    }
}

struct ActivityView: View {
    @Environment(AppModel.self) private var model
    @State private var searchText = ""
    @FocusState private var searchFocused: Bool
    @State private var filters = ActivityFilterConfiguration()
    @State private var filterPresentation: ActivityFilterPresentation?
    @State private var merchantPresentation: ActivityMerchantPresentation?
    @State private var selectedMerchant: ActivityMerchantSelection?
    @State private var exportPresentation: TransactionExportPresentation?

    private var allEntries: [ActivityEntry] {
        let overrides = model.settings.transactionInitialLoadOverrides
        return model.cards.flatMap { card in
            let initialLoadIDs = TransactionInitialLoad.ids(for: card, overrides: overrides)
            return card.transactions.map { transaction in
                let isInitialLoad = initialLoadIDs.contains(transaction.id)
                let overrideKey = TransactionInitialLoad.key(cardID: card.id, transactionID: transaction.id)
                return ActivityEntry(
                    card: card,
                    transaction: transaction,
                    isInitialLoad: isInitialLoad,
                    isInitialLoadInferred: isInitialLoad && overrides[overrideKey] == nil
                )
            }
        }
    }

    private func visibleEntries(
        from entries: [ActivityEntry],
        query: String,
        includeDirection: Bool = true,
        includeMerchant: Bool = true,
        includeSearch: Bool = true
    ) -> [ActivityEntry] {
        let calendar = Calendar.current
        let now = Date()
        let lowerBound: Date?
        let upperBound: Date?

        switch filters.dateRange {
        case .all:
            lowerBound = nil
            upperBound = nil
        case .last30Days:
            lowerBound = calendar.date(byAdding: .day, value: -30, to: now)
            upperBound = nil
        case .last90Days:
            lowerBound = calendar.date(byAdding: .day, value: -90, to: now)
            upperBound = nil
        case .custom:
            lowerBound = calendar.startOfDay(for: min(filters.startDate, filters.endDate))
            upperBound = calendar.date(
                byAdding: .day,
                value: 1,
                to: calendar.startOfDay(for: max(filters.startDate, filters.endDate))
            )
        }

        let selectedCardIDs = filters.selectedCardIDs
        let filtered = entries.filter { entry in
            if includeDirection && !filters.direction.includes(entry.amount) {
                return false
            }
            if !filters.amountRange.includes(entry.amount) {
                return false
            }
            if filters.hideInitialLoads && entry.isInitialLoad {
                return false
            }
            if !selectedCardIDs.isEmpty && !selectedCardIDs.contains(entry.cardID) {
                return false
            }
            if let lowerBound, entry.date < lowerBound {
                return false
            }
            if let upperBound, entry.date >= upperBound {
                return false
            }
            if includeMerchant, let selectedMerchant,
               ActivityMerchantSummary.normalizedKey(entry.description) != selectedMerchant.key {
                return false
            }
            return !includeSearch || query.isEmpty
                || entry.description.localizedCaseInsensitiveContains(query)
                || entry.cardName.localizedCaseInsensitiveContains(query)
                || entry.last4.contains(query)
        }

        return filtered.sorted { lhs, rhs in
            switch filters.sort {
            case .newest:
                if lhs.date != rhs.date { return lhs.date > rhs.date }
            case .oldest:
                if lhs.date != rhs.date { return lhs.date < rhs.date }
            case .highestAmount:
                if TransactionAmountOrder.highest.precedes(lhs.amount, rhs.amount) { return true }
                if TransactionAmountOrder.highest.precedes(rhs.amount, lhs.amount) { return false }
            case .lowestAmount:
                if TransactionAmountOrder.lowest.precedes(lhs.amount, rhs.amount) { return true }
                if TransactionAmountOrder.lowest.precedes(rhs.amount, lhs.amount) { return false }
            }
            return lhs.id < rhs.id
        }
    }

    var body: some View {
        let entries = allEntries
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filteredEntries = entries.isEmpty ? [] : visibleEntries(from: entries, query: query)
        let merchantRankingEntries = entries.isEmpty ? [] : visibleEntries(
            from: entries,
            query: "",
            includeDirection: false,
            includeMerchant: false,
            includeSearch: false
        )
        let topMerchants = ActivityMerchantSummary.ranked(from: merchantRankingEntries.map {
            ActivityMerchantTransaction(description: $0.description, amount: $0.amount, isInitialLoad: $0.isInitialLoad)
        })

        ZStack {
            VaultBackground()
            VStack(spacing: 0) {
                searchControls(topMerchants: topMerchants)
                List {
                    if entries.isEmpty {
                        emptyActivity
                    } else {
                        filteredSummary(total: filteredEntries.reduce(0) { $0 + $1.amount }, count: filteredEntries.count)

                        if filteredEntries.isEmpty {
                            noResults
                        } else {
                            Section {
                                ForEach(filteredEntries) { entry in
                                    Button {
                                        model.routePath.append(.detail(entry.cardID))
                                    } label: {
                                        ActivityTransactionRow(entry: entry)
                                    }
                                    .buttonStyle(.plain)
                                    .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                                    .listRowSeparator(.hidden)
                                    .listRowBackground(Color.clear)
                                    .accessibilityIdentifier("activity.transaction.\(entry.id)")
                                    .accessibilityHint("Open \(entry.cardName)")
                                    .contextMenu {
                                        if entry.amount > 0 {
                                            Button(entry.isInitialLoad ? "Not an Initial Load" : "Mark as Initial Load") {
                                                model.setTransactionInitialLoad(
                                                    cardID: entry.cardID,
                                                    transactionID: entry.transactionID,
                                                    isInitialLoad: !entry.isInitialLoad
                                                )
                                            }
                                            .accessibilityIdentifier("activity.load.mark.\(entry.id)")

                                            let overrideKey = TransactionInitialLoad.key(
                                                cardID: entry.cardID,
                                                transactionID: entry.transactionID
                                            )
                                            if model.settings.transactionInitialLoadOverrides[overrideKey] != nil {
                                                Button("Reset Initial Load Detection") {
                                                    model.setTransactionInitialLoad(
                                                        cardID: entry.cardID,
                                                        transactionID: entry.transactionID,
                                                        isInitialLoad: nil
                                                    )
                                                }
                                                .accessibilityIdentifier("activity.load.reset.\(entry.id)")
                                            }
                                        }
                                    }
                                }
                            } header: {
                                Text("\(filteredEntries.count) transaction\(filteredEntries.count == 1 ? "" : "s")")
                                    .textCase(nil)
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .environment(\.defaultMinListRowHeight, 1)
                .vaultFloatingBarScrollClearance()
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .navigationTitle("Activity")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    searchFocused = false
                    exportPresentation = TransactionExportPresentation(rows: filteredEntries.map { entry in
                        TransactionExportRow(cardName: entry.cardName, network: entry.network.displayName,
                            last4: entry.last4, isArchived: entry.isArchived, date: entry.date,
                            description: entry.description, amount: entry.amount, isInitialLoad: entry.isInitialLoad)
                    })
                } label: { Label("Export", systemImage: "square.and.arrow.up") }
                .disabled(filteredEntries.isEmpty)
                .accessibilityIdentifier("activity.export")
            }
        }
        .sheet(item: $exportPresentation) { presentation in
            TransactionExportView(rows: presentation.rows)
        }
        .sheet(item: $filterPresentation) { presentation in
            ActivityFilterSheet(
                cards: model.cards,
                initialConfiguration: presentation.configuration
            ) { updatedFilters in
                filters = updatedFilters
            }
        }
        .sheet(item: $merchantPresentation) { presentation in
            ActivityMerchantSheet(summaries: presentation.summaries, dateScope: presentation.dateScope) { merchant in
                selectedMerchant = ActivityMerchantSelection(key: merchant.key, name: merchant.name)
                searchText = ""
                searchFocused = false
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("activity.screen")
    }

    private var hasChanges: Bool {
        !searchText.isEmpty || selectedMerchant != nil || filters.hasFilters || filters.sort != .newest
    }

    private func resetAll() {
        searchText = ""
        selectedMerchant = nil
        filters = ActivityFilterConfiguration()
        searchFocused = false
    }

    private func searchControls(topMerchants: [ActivityMerchantSummary]) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search merchants, cards, or last 4", text: $searchText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($searchFocused)
                    .onSubmit { searchFocused = false }
                    .accessibilityIdentifier("activity.search")
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Clear search")
                    .accessibilityIdentifier("activity.search.clear")
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, 4)
            .frame(minHeight: 48)
            .vaultGlass(cornerRadius: 14)

            directionPicker

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    topMerchantsButton(summaries: topMerchants)
                    hideInitialLoadsToggle
                }
                VStack(alignment: .leading, spacing: 4) {
                    topMerchantsButton(summaries: topMerchants)
                    hideInitialLoadsToggle
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    filterButton
                    Spacer(minLength: 0)
                    sortMenu
                }
                VStack(alignment: .leading, spacing: 4) {
                    filterButton
                    sortMenu
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if filters.sort == .highestAmount || filters.sort == .lowestAmount {
                Text("Amount sorting ignores +/− signs.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("activity.sort.magnitude-note")
            }
            if hasChanges {
                HStack {
                    Text(filters.hasFilters || selectedMerchant != nil || !searchText.isEmpty ? "Filtered activity" : "All activity")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Reset all", action: resetAll)
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("activity.reset")
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
    }

    private var directionPicker: some View {
        Picker("Direction", selection: $filters.direction) {
            ForEach(TransactionDirectionFilter.allCases) { direction in
                Text(direction.rawValue)
                    .tag(direction)
                    .accessibilityIdentifier("activity.direction.\(direction.rawValue.lowercased())")
            }
        }
        .pickerStyle(.segmented)
        .accessibilityLabel("Activity direction")
        .accessibilityIdentifier("activity.direction")
    }

    private var hideInitialLoadsToggle: some View {
        Toggle("Hide initial loads", isOn: $filters.hideInitialLoads)
            .font(.subheadline.weight(.semibold))
            .frame(minHeight: 44)
            .accessibilityIdentifier("activity.hideInitialLoads")
            .accessibilityHint(
                "Uses each card’s earliest recorded credit. Press and hold a transaction to correct it. "
                    + "History can be incomplete; hiding only filters Activity and does not delete transactions."
            )
    }

    private var filterButton: some View {
        Button {
            searchFocused = false
            filterPresentation = ActivityFilterPresentation(configuration: filters)
        } label: {
            Label(filters.activeControlCount == 0 ? "Filters" : "Filters (\(filters.activeControlCount))",
                  systemImage: "line.3.horizontal.decrease")
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
                .fixedSize(horizontal: true, vertical: false)
        }
        .accessibilityIdentifier("activity.filters")
    }

    private func topMerchantsButton(summaries: [ActivityMerchantSummary]) -> some View {
        Button {
            searchFocused = false
            merchantPresentation = ActivityMerchantPresentation(summaries: summaries, dateScope: dateScope)
        } label: {
            Label {
                Text(selectedMerchant?.name ?? "Top Merchants")
                    .lineLimit(1)
                    .truncationMode(.tail)
            } icon: {
                Image(systemName: "storefront")
            }
            .font(.subheadline.weight(.semibold))
            .frame(minHeight: 44)
            .frame(maxWidth: 158)
            .fixedSize(horizontal: selectedMerchant == nil, vertical: false)
        }
        .accessibilityIdentifier("activity.merchants")
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort activity", selection: $filters.sort) {
                ForEach(ActivitySortOption.allCases) { option in
                    Text(option.rawValue).tag(option)
                }
            }
        } label: {
            Label("Sort: \(filters.sort.rawValue)", systemImage: "arrow.up.arrow.down")
                .font(.subheadline)
                .frame(minHeight: 44)
                .fixedSize(horizontal: true, vertical: false)
        }
        .accessibilityIdentifier("activity.sort")
    }

    private var dateScope: String {
        guard filters.dateRange == .custom else { return filters.dateRange.rawValue }
        let start = min(filters.startDate, filters.endDate).formatted(date: .abbreviated, time: .omitted)
        let end = max(filters.startDate, filters.endDate).formatted(date: .abbreviated, time: .omitted)
        return "\(start) – \(end)"
    }

    private func scopeChip(_ title: String, id: String, remove: @escaping () -> Void) -> some View {
        Button(action: remove) {
            HStack(spacing: 8) {
                Text(title).multilineTextAlignment(.leading)
                Image(systemName: "xmark.circle.fill")
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(VaultTheme.electricBlue.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove \(title)")
        .accessibilityIdentifier(id)
    }

    private func filteredSummary(total: Double, count: Int) -> some View {
        let amountSummary: (title: String, value: Double)
        switch filters.direction {
        case .all:
            amountSummary = ("Net amount", total)
        case .debits:
            amountSummary = ("Total spent", abs(total))
        case .credits:
            amountSummary = ("Total credited", total)
        }

        return VStack(alignment: .leading, spacing: 10) {
            Text("\(filters.direction == .all ? "All transactions" : filters.direction.rawValue) • \(filters.selectedCardIDs.isEmpty ? "All cards" : "Selected cards") • \(dateScope)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("activity.scope")
            if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                scopeChip("Search: “\(searchText)”", id: "activity.filter.remove.search") { searchText = "" }
            }
            if let selectedMerchant {
                scopeChip(selectedMerchant.name, id: "activity.filter.remove.merchant") {
                    self.selectedMerchant = nil
                }
            }
            if filters.dateRange != .all {
                scopeChip(dateScope, id: "activity.filter.remove.date") { filters.dateRange = .all }
            }
            if filters.amountRange.isActive {
                scopeChip(amountRangeScope, id: "activity.filter.remove.amount") {
                    filters.amountRange = TransactionAmountRange()
                }
            }
            if filters.hideInitialLoads {
                scopeChip("Initial loads hidden", id: "activity.filter.remove.initialLoads") {
                    filters.hideInitialLoads = false
                }
            }
            ForEach(model.cards.filter { filters.selectedCardIDs.contains($0.id) }) { card in
                scopeChip("\(card.displayName) •••• \(card.last4)", id: "activity.filter.remove.card.\(card.id)") {
                    filters.selectedCardIDs.remove(card.id)
                }
            }
            HStack(spacing: 20) {
                summaryMetric(title: amountSummary.title, value: amountSummary.value.formatted(.currency(code: "USD")))
                Divider().frame(height: 36)
                summaryMetric(title: "Transactions", value: count.formatted())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .vaultGlass(cornerRadius: 18)
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("activity.summary")
    }

    private var amountRangeScope: String {
        let minimum = filters.amountRange.minimum?.formatted(.currency(code: "USD"))
        let maximum = filters.amountRange.maximum?.formatted(.currency(code: "USD"))
        switch (minimum, maximum) {
        case let (.some(minimum), .some(maximum)):
            return "Amount: \(minimum)–\(maximum)"
        case let (.some(minimum), .none):
            return "Amount: at least \(minimum)"
        case let (.none, .some(maximum)):
            return "Amount: up to \(maximum)"
        case (.none, .none):
            return "Amount"
        }
    }

    private func summaryMetric(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var emptyActivity: some View {
        ContentUnavailableView {
            Label("No activity yet", systemImage: "clock.arrow.circlepath")
        } description: {
            Text("Refresh a card balance to bring its available transactions into one private view.")
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .accessibilityIdentifier("activity.empty")
    }

    private var noResults: some View {
        ContentUnavailableView {
            Label("No matching transactions", systemImage: "magnifyingglass")
        } description: {
            Text("Try another merchant, card, or filter.")
        } actions: {
            Button("Clear search and filters") {
                resetAll()
            }
            .vaultPrimaryButton()
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .accessibilityIdentifier("activity.no-results")
    }
}

private struct ActivityTransactionRow: View {
    @Environment(\.colorScheme) private var colorScheme
    let entry: ActivityEntry

    var body: some View {
        VaultSurface(padding: 12) {
            HStack(spacing: 12) {
                TransactionIcon(amount: entry.amount)
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.description)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if entry.isInitialLoad {
                        Text(entry.isInitialLoadInferred ? "Initial load (inferred)" : "Initial load")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(TransactionAppearance(amount: entry.amount).amountColor(for: colorScheme))
                    }
                    HStack(spacing: 5) {
                        Text(entry.cardName)
                            .lineLimit(1)
                        Text("•••• \(entry.last4)")
                            .fontDesign(.monospaced)
                        if entry.isArchived {
                            Image(systemName: "archivebox.fill")
                                .accessibilityLabel("Archived card")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    Text(entry.date.formatted(.dateTime.month(.abbreviated).day().year().hour().minute()))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                TransactionAmountLabel(amount: entry.amount)
            }
            .contentShape(Rectangle())
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(entry.description), \(TransactionAppearance(amount: entry.amount).accessibilityLabel), "
                + "\(entry.cardName) ending \(entry.last4), "
                + entry.date.formatted(date: .complete, time: .shortened)
                + (entry.isInitialLoad ? ", Initial load" : "")
        )
    }
}

private struct ActivityFilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    let cards: [VaultCard]
    let onApply: (ActivityFilterConfiguration) -> Void
    @State private var configuration: ActivityFilterConfiguration
    @State private var minimumAmountText: String
    @State private var maximumAmountText: String
    @State private var amountError: String?

    init(
        cards: [VaultCard],
        initialConfiguration: ActivityFilterConfiguration,
        onApply: @escaping (ActivityFilterConfiguration) -> Void
    ) {
        self.cards = cards
        self.onApply = onApply
        _configuration = State(initialValue: initialConfiguration)
        _minimumAmountText = State(initialValue: Self.formatAmount(initialConfiguration.amountRange.minimum))
        _maximumAmountText = State(initialValue: Self.formatAmount(initialConfiguration.amountRange.maximum))
        _amountError = State(initialValue: nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Date range") {
                    Picker("Range", selection: $configuration.dateRange) {
                        ForEach(ActivityDateRange.allCases) { range in
                            Text(range.rawValue).tag(range)
                        }
                    }
                    .accessibilityIdentifier("activity.dateRange")
                    if configuration.dateRange == .custom {
                        DatePicker("From", selection: $configuration.startDate, displayedComponents: .date)
                        DatePicker("Through", selection: $configuration.endDate, displayedComponents: .date)
                    }
                }

                Section("Amount") {
                    HStack(spacing: 12) {
                        TextField("Min ($)", text: $minimumAmountText)
                            .keyboardType(.decimalPad)
                            .accessibilityIdentifier("activity.amount.minimum")
                        TextField("Max ($)", text: $maximumAmountText)
                            .keyboardType(.decimalPad)
                            .accessibilityIdentifier("activity.amount.maximum")
                    }
                    Text("Uses transaction size, regardless of credit or debit.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let amountError {
                        Text(amountError)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("activity.amount.error")
                    }
                }

                Section("Cards") {
                    Button {
                        configuration.selectedCardIDs.removeAll()
                    } label: {
                        selectionRow(
                            title: "All cards",
                            subtitle: "\(cards.count) card\(cards.count == 1 ? "" : "s")",
                            isSelected: configuration.selectedCardIDs.isEmpty
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("activity.filter.cards.all")

                    ForEach(cards) { card in
                        Button {
                            toggleCard(card.id)
                        } label: {
                            selectionRow(
                                title: card.displayName,
                                subtitle: "•••• \(card.last4)\(card.isArchived ? " • Archived" : "")",
                                isSelected: configuration.selectedCardIDs.contains(card.id)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("activity.filter.card.\(card.id)")
                    }
                }

                Section {
                    Button("Reset filters") {
                        let sort = configuration.sort
                        configuration = ActivityFilterConfiguration()
                        configuration.sort = sort
                        minimumAmountText = ""
                        maximumAmountText = ""
                        amountError = nil
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("activity.filters.reset")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        applyFilters()
                    }
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("activity.filters.apply")
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onChange(of: minimumAmountText) { _, _ in amountError = nil }
        .onChange(of: maximumAmountText) { _, _ in amountError = nil }
    }

    private func applyFilters() {
        do {
            var updatedConfiguration = configuration
            updatedConfiguration.amountRange = try TransactionAmountRange.parse(
                minimum: minimumAmountText,
                maximum: maximumAmountText,
                locale: .current
            )
            onApply(updatedConfiguration)
            dismiss()
        } catch {
            amountError = error.localizedDescription
        }
    }

    private static func formatAmount(_ amount: Double?) -> String {
        guard let amount else { return "" }
        let formatter = NumberFormatter()
        formatter.locale = .current
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 6
        return formatter.string(from: NSNumber(value: amount)) ?? String(amount)
    }

    private func selectionRow(title: String, subtitle: String, isSelected: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(VaultTheme.electricBlue)
            }
        }
        .contentShape(Rectangle())
    }

    private func toggleCard(_ cardID: String) {
        if configuration.selectedCardIDs.contains(cardID) {
            configuration.selectedCardIDs.remove(cardID)
        } else {
            configuration.selectedCardIDs.insert(cardID)
        }
    }
}

private struct ActivityMerchantSheet: View {
    @Environment(\.dismiss) private var dismiss
    let summaries: [ActivityMerchantSummary]
    let dateScope: String
    let onSelect: (ActivityMerchantSummary) -> Void
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    private var matches: [ActivityMerchantSummary] {
        let key = ActivityMerchantSummary.normalizedKey(query)
        return key.isEmpty ? summaries : summaries.filter { $0.key.contains(key) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Search top merchants", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .focused($searchFocused)
                        .onSubmit { searchFocused = false }
                        .accessibilityIdentifier("activity.merchants.search")
                } footer: {
                    Text("\(dateScope) · Selected cards and amount filters apply. Purchase spend excludes credits and initial loads.")
                }
                Section("Top 10 by spend") {
                    if matches.isEmpty {
                        ContentUnavailableView(
                            summaries.isEmpty ? "No merchant spend" : "No matching merchants",
                            systemImage: "storefront",
                            description: Text(summaries.isEmpty
                                ? "No purchases match the selected period and filters."
                                : "Try another name from the top ten merchants.")
                        )
                        .accessibilityIdentifier("activity.merchants.empty")
                    } else {
                        ForEach(matches) { merchant in
                            Button {
                                onSelect(merchant)
                                dismiss()
                            } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 16) {
                                    Text(merchant.name)
                                        .foregroundStyle(.primary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Text(merchant.spend.formatted(.currency(code: "USD")))
                                        .monospacedDigit()
                                        .foregroundStyle(.primary)
                                        .fixedSize()
                                }
                                .padding(.vertical, 6)
                            }
                            .accessibilityLabel("\(merchant.name), \(merchant.spend.formatted(.currency(code: "USD"))) spent")
                            .accessibilityHint("Search transactions for this merchant")
                            .accessibilityIdentifier("activity.merchants.row.\(merchant.key)")
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Top Merchants")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
