import Networking
import SwiftUI
import TransactionKit

struct RowDetailView: View {
    let model: ReconcileViewModel
    let row: ActionRow
    @State private var payee: String
    @State private var suggestions: [String] = []
    @State private var isChoosingCategory = false

    init(model: ReconcileViewModel, row: ActionRow) {
        self.model = model
        self.row = row
        _payee = State(initialValue: model.draft(for: row).payee)
    }

    var body: some View {
        switch row.kind {
        case .amend:
            amendForm
        case .query:
            queryForm
        case .add, .share:
            if case let .linked(_, accountName) = row.transfer {
                transferForm(accountName: accountName)
            } else {
                editorForm
            }
        }
    }

    private var everydayAccountName: String {
        model.saverDirectory.ynabAccountName(id: model.settings.ynabAccountID)
            ?? model.selectionDisplayName(for: .ynabAccount)
    }

    /// A linked Saver move has nothing to edit: YNAB needs only the two accounts.
    private func transferForm(accountName: String) -> some View {
        let everyday = everydayAccountName
        let isOut = row.balanceEffectCents < 0
        return Form {
            Group {
                Section("Transaction") {
                    LabeledContent("Date", value: row.date.entryText())
                    LabeledContent("Amount") {
                        Text(verbatim: Money(cents: row.balanceEffectCents).dollars)
                    }
                }

                Section {
                    LabeledContent("From", value: isOut ? everyday : accountName)
                    LabeledContent("To", value: isOut ? accountName : everyday)
                    LabeledContent("Category", value: "Not needed")
                } header: {
                    Text("In YNAB")
                } footer: {
                    Text("YNAB adds this to both accounts. Money moved to a Saver isn't spending.")
                }

                Section {
                    NavigationLink("Change Saver link") {
                        SaverLinksView(model: model)
                    }
                }
            }
            .appCardRows()
        }
        .appListSurface()
        .navigationTitle("Transfer")
    }

    /// Corrections are made by hand in YNAB, so there is nothing to edit or send here.
    private var amendForm: some View {
        Form {
            Group {
                if let whatHappened = row.whatHappened, let whatToDo = row.whatToDo {
                    Section("What happened") {
                        Text(whatHappened)
                    }

                    Section {
                        Label {
                            Text(whatToDo)
                        } icon: {
                            Image(systemName: "pencil")
                                .accessibilityHidden(true)
                        }
                        .accessibilityElement(children: .combine)
                    } header: {
                        Text("What to do")
                    } footer: {
                        Text("There's no send button: corrections are made by hand in YNAB, and this row disappears on the next refresh once YNAB matches.")
                    }
                }

                Section("YNAB entry") {
                    ynabEntryRows
                }

                if let amend = row.amend {
                    Section("Should be") {
                        LabeledContent("Correct amount") {
                            Text(verbatim: Money(cents: amend.correctedCents).dollars)
                        }
                        LabeledContent("Difference") {
                            Text(verbatim: Money(cents: amend.differenceCents).dollars)
                        }
                    }
                }
            }
            .appCardRows()
        }
        .appListSurface()
        .navigationTitle("These amounts don't match")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var queryForm: some View {
        Form {
            Group {
                Section("YNAB entry") {
                    ynabEntryRows
                }

                Section {
                    Label {
                        Text("No matching Up transaction — check it, or delete it in YNAB")
                    } icon: {
                        Image(systemName: "questionmark.circle")
                            .accessibilityHidden(true)
                    }
                    .accessibilityElement(children: .combine)
                } header: {
                    Text("What to do")
                }
            }
            .appCardRows()
        }
        .appListSurface()
        .navigationTitle("In YNAB, but not in Up")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Date, payee, category and current amount of the YNAB entry.
    @ViewBuilder
    private var ynabEntryRows: some View {
        if let entry = row.ynabEntry {
            LabeledContent("Date", value: entry.date.entryText())
            LabeledContent("Payee", value: entry.payee.isEmpty ? "No payee" : entry.payee)
            LabeledContent("Category", value: entry.category ?? "No category")
            LabeledContent("Current amount") {
                Text(verbatim: Money(cents: entry.cents).dollars)
            }
        } else {
            Text("This YNAB entry is no longer available.")
                .foregroundStyle(.secondary)
        }
    }

    private var editorForm: some View {
        Form {
            Group {
                Section("Transaction") {
                LabeledContent("Date", value: row.date.entryText())
                LabeledContent("Amount") {
                    Text(verbatim: Money(cents: row.balanceEffectCents).dollars)
                }
            }

            if row.kind == .share {
                Section {
                    NavigationLink {
                        SplitPickerView(model: model, depositID: row.id)
                    } label: {
                        Label("Review split match", systemImage: "arrow.triangle.branch")
                    }
                    .accessibilityHint("Opens the ranked split candidates")
                } footer: {
                    Text(row.detail)
                }
            }

            Section("Payee") {
                TextField("Payee name", text: $payee)
                    .textContentType(.organizationName)
                    .accessibilityHint("Free text is allowed")
                    .onChange(of: payee, initial: true) { _, newValue in
                        model.setPayee(newValue, for: row.id)
                        updateSuggestions(for: newValue)
                    }
                if !suggestions.isEmpty {
                    ForEach(suggestions, id: \.self) { suggestion in
                        Button(suggestion) {
                            payee = suggestion
                        }
                        .accessibilityLabel("Use payee \(suggestion)")
                    }
                }
            }

                Section {
                    Button {
                        isChoosingCategory = true
                    } label: {
                        HStack(spacing: 10) {
                            LabeledContent("Category") {
                                Text(model.draft(for: row).categoryName ?? "Choose a category")
                                    .foregroundStyle(
                                        model.draft(for: row).categoryID == nil
                                            ? AnyShapeStyle(AppTheme.standout)
                                            : AnyShapeStyle(.secondary)
                                    )
                            }
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .foregroundStyle(.primary)
                    .accessibilityHint("Choose a category from the YNAB category list")
                } footer: {
                    Text("A category must be selected from YNAB. Typed category names are not accepted.")
                }

                if let cover = row.cover {
                    Section {
                        LabeledContent("From", value: cover.ynabAccountName)
                        LabeledContent("To", value: everydayAccountName)
                        LabeledContent("Amount") {
                            Text(verbatim: Money(cents: cover.cents).dollars)
                        }
                    } header: {
                        Text("Covered from a Saver")
                    } footer: {
                        Text("This is sent to YNAB with the purchase, as a transfer.")
                    }
                }
            }
            .appCardRows()
        }
        .appListSurface()
        .navigationTitle("Transaction details")
        .sheet(isPresented: $isChoosingCategory) {
            CategoryPickerView(model: model, row: row)
        }
    }

    private func updateSuggestions(for query: String) {
        guard !query.isEmpty else {
            suggestions = Array(model.payees.prefix(5))
            return
        }
        suggestions = Array(model.payees.lazy.filter {
            $0.localizedCaseInsensitiveContains(query) && $0.caseInsensitiveCompare(query) != .orderedSame
        }.prefix(5))
    }
}

/// The category card: slides up over the list, titled with the entry it is for.
struct CategoryPickerView: View {
    let model: ReconcileViewModel
    let row: ActionRow
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var searchText = ""
    @State private var visibleGroups: [YNABCategoryGroup]

    init(model: ReconcileViewModel, row: ActionRow) {
        self.model = model
        self.row = row
        _visibleGroups = State(initialValue: model.categories)
    }

    var body: some View {
        NavigationStack {
            categoryList
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                            .foregroundStyle(.white)
                    }
                    // The standard subtitle is tinted, which is hard to read on the gradient.
                    ToolbarItem(placement: .largeSubtitle) {
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.white)
                    }
                    ToolbarItem(placement: .subtitle) {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.white)
                    }
                }
        }
        .presentationDetents([.fraction(0.82), .large])
        .presentationBackground { AppGradientBackground() }
    }

    private var subtitle: String {
        "\(Money(cents: row.balanceEffectCents).signedDollars) · \(row.date.entryText())"
    }

    private var categoryList: some View {
        List {
            Group {
                if let readyToAssign = visibleReadyToAssign {
                    Section {
                        categoryButton(readyToAssign)
                    } header: {
                        Text("Money in")
                            .accessibilityAddTraits(.isHeader)
                    } footer: {
                        Text("Only shown for money coming in.")
                    }
                }
                let suggestions = searchText.isEmpty ? model.suggestedCategories(for: row) : []
                // "Left to spend" is said once, over the first amounts.
                let isSaidOverSuggestions = hasAmounts(suggestions)
                let groupSayingIt = isSaidOverSuggestions ? nil : visibleGroups.first { hasAmounts($0.categories) }?.id
                if !suggestions.isEmpty {
                    Section {
                        ForEach(suggestions, id: \.id) { category in
                            categoryButton(category, isSuggestion: true)
                        }
                    } header: {
                        CategorySectionHeader(
                            title: "Suggested",
                            titleStyle: AnyShapeStyle(AppTheme.standout),
                            saysLeftToSpend: isSaidOverSuggestions
                        )
                    }
                }
                ForEach(visibleGroups, id: \.id) { group in
                Section {
                    ForEach(group.categories, id: \.id) { category in
                        categoryButton(category)
                    }
                } header: {
                    CategorySectionHeader(title: group.name, saysLeftToSpend: group.id == groupSayingIt)
                }
                }
            }
            .appCardRows()
        }
        .appListSurface()
        .navigationTitle(row.title)
        .navigationSubtitle(subtitle)
        .navigationBarTitleDisplayMode(.large)
        .searchable(
            text: $searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search categories"
        )
        .onChange(of: searchText, initial: true) { _, query in
            updateVisibleGroups(query: query)
        }
        .overlay {
            if visibleGroups.isEmpty, visibleReadyToAssign == nil {
                ContentUnavailableView.search(text: searchText)
            }
        }
    }

    /// "Ready to Assign", for a deposit whose search text fits it.
    private var visibleReadyToAssign: YNABCategory? {
        guard model.offersReadyToAssign(for: row), let category = model.readyToAssign else { return nil }
        guard searchText.isEmpty || category.name.localizedCaseInsensitiveContains(searchText) else { return nil }
        return category
    }

    private func hasAmounts(_ categories: [YNABCategory]) -> Bool {
        categories.contains { leftToSpend(in: $0) != nil }
    }

    /// What YNAB says the category has left. Nil for Ready to Assign, or when it isn't known.
    private func leftToSpend(in category: YNABCategory) -> Money? {
        guard category.id != model.readyToAssign?.id else { return nil }
        return model.categoryBalances[category.id].map(Money.init(cents:))
    }

    private func categoryButton(_ category: YNABCategory, isSuggestion: Bool = false) -> some View {
        let isSelected = model.selectedCategory(for: row)?.id == category.id
        let left = leftToSpend(in: category)
        let isLargeText = dynamicTypeSize.isAccessibilitySize
        let layout = isLargeText
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return Button {
            model.setCategory(category, for: row)
            dismiss()
        } label: {
            HStack {
                layout {
                    if isSuggestion {
                        SuggestedCategoryLabel(name: category.name)
                    } else {
                        Text(category.name)
                    }
                    if !isLargeText { Spacer(minLength: 0) }
                    if let left {
                        Text(verbatim: left.dollars)
                            .monospacedDigit()
                            .foregroundStyle(left.leftToSpendStyle)
                            .fixedSize(horizontal: !isLargeText, vertical: true)
                    }
                }
                if isLargeText { Spacer(minLength: 0) }
                if isSelected {
                    Image(systemName: "checkmark")
                        .accessibilityHidden(true)
                }
            }
        }
        .foregroundStyle(.primary)
        .accessibilityLabel(
            (isSuggestion ? "Suggested category: " : "")
                + [category.name, left?.spokenLeftToSpend].compactMap { $0 }.joined(separator: ", ")
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func updateVisibleGroups(query: String) {
        guard !query.isEmpty else {
            visibleGroups = model.categories
            return
        }
        visibleGroups = model.categories.compactMap { group in
            let matches = group.categories.filter { $0.name.localizedCaseInsensitiveContains(query) }
            guard !matches.isEmpty else { return nil }
            return YNABCategoryGroup(id: group.id, name: group.name, categories: matches)
        }
    }
}

/// A group's name and, over the first amounts of the card, what they are.
private struct CategorySectionHeader: View {
    let title: String
    /// By default the header's own colour, which is already secondary.
    var titleStyle = AnyShapeStyle(.primary)
    let saysLeftToSpend: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isLargeText = dynamicTypeSize.isAccessibilitySize
        let layout = isLargeText
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            Text(title)
                .foregroundStyle(titleStyle)
                .accessibilityAddTraits(.isHeader)
            if saysLeftToSpend {
                if !isLargeText { Spacer(minLength: 0) }
                Text("Left to spend")
                    .font(.subheadline)
                    // Every row says it.
                    .accessibilityHidden(true)
            }
        }
    }
}

#if DEBUG
#Preview("Row detail") {
    let model = ReconcileViewModel.fixturePreview()
    let row = model.actionGroups.first(where: { $0.id == .add })!.rows.first!
    NavigationStack {
        RowDetailView(model: model, row: row)
    }
}

#Preview("Row detail · Add") {
    let model = ReconcileViewModel.fixturePreview()
    let row = model.actionGroups.first(where: { $0.id == .add })!.rows.first!
    NavigationStack {
        RowDetailView(model: model, row: row)
    }
}

#Preview("Correct amount · Typo") {
    let model = ReconcileViewModel.fixturePreview()
    let row = model.actionGroups.first(where: { $0.id == .amend })!.rows.first!
    NavigationStack {
        RowDetailView(model: model, row: row)
    }
}

#Preview("Correct amount · Settled differently") {
    NavigationStack {
        RowDetailView(model: .fixturePreview(), row: .settledDifferentlyPreview())
    }
}

#Preview("Correct amount · Repaid half · Dark") {
    NavigationStack {
        RowDetailView(model: .fixturePreview(), row: .repaidHalfPreview())
    }
    .preferredColorScheme(.dark)
}

#Preview("Correct amount · Repaid half · AX5") {
    NavigationStack {
        RowDetailView(model: .fixturePreview(), row: .repaidHalfPreview())
    }
    .environment(\.dynamicTypeSize, .accessibility5)
}

#Preview("Correct amount · Repaid in full") {
    NavigationStack {
        RowDetailView(model: .fixturePreview(), row: .repaidInFullPreview())
    }
}

#Preview("Check yourself") {
    let model = ReconcileViewModel.fixturePreview()
    let row = model.actionGroups.first(where: { $0.id == .query })!.rows.first!
    NavigationStack {
        RowDetailView(model: model, row: row)
    }
}

#Preview("Transfer") {
    let model = ReconcileViewModel.sharedAccountLaunch(linked: true)
    let row = model.actionGroups.first(where: { $0.id == .add })!.rows.first(where: { $0.id == "fake-holiday-out" })!
    NavigationStack {
        RowDetailView(model: model, row: row)
    }
}

#Preview("Category picker · Money in") {
    let model = ReconcileViewModel.sharedAccountLaunch(linked: true)
    let row = model.actionGroups.first(where: { $0.id == .add })!.rows.first(where: { $0.id == "fake-alex-in" })!
    CategoryPickerView(model: model, row: row)
}

#Preview("Category picker · Dark") {
    let model = ReconcileViewModel.fixturePreview()
    let row = model.actionGroups.first(where: { $0.id == .add })!.rows.first!
    CategoryPickerView(model: model, row: row)
    .preferredColorScheme(.dark)
}
#endif
