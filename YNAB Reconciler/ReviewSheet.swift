import SwiftUI
import TransactionKit

struct ReviewSheet: View {
    let model: ReconcileViewModel
    /// The review the sheet was opened with, still shown while it closes after a send.
    private let opened: SendReview
    @Environment(\.dismiss) private var dismiss
    @State private var sheetHeight: CGFloat = 0
    @State private var movementsHeight: CGFloat = 0

    init(model: ReconcileViewModel, review: SendReview) {
        self.model = model
        opened = review
    }

    /// The check before sending can replace the review while the sheet is open.
    private var review: SendReview { model.review ?? opened }

    /// With many Savers or very large text the amounts would hide the list, so they go to its end.
    private var movementsScroll: Bool {
        movementsHeight > sheetHeight / 2
    }

    var body: some View {
        NavigationStack {
            List {
                Group {
                    if !review.removed.isEmpty {
                        Section {
                            RemovedRowsNotice(review: review)
                        }
                        Section(review.alreadyInYNABCount > 0 ? "Already in YNAB" : "Taken out") {
                            ForEach(review.removed) { removed in
                                ReviewTransactionRow(row: removed.row, note: removed.note)
                            }
                        }
                    }

                    if !review.rows.isEmpty {
                        Section {
                            ForEach(review.rows) { row in
                                ReviewTransactionRow(row: row)
                            }
                        } header: {
                            Text(review.removed.isEmpty ? review.countLabel : "\(review.countLabel) to send")
                        }
                    }

                if model.settings.dryRun {
                    Section("Exact JSON payload") {
                        Text(verbatim: review.payloadJSON)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                    }
                }

                    if let message = model.sendResultMessage {
                        Section {
                            Text(message)
                                .foregroundStyle(
                                    model.settings.dryRun ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red)
                                )
                        }
                    }

                    if movementsScroll {
                        MovementSections(review: review)
                    }
                }
                .appCardRows()
            }
            .appListSurface()
            .navigationTitle(model.settings.dryRun ? "Review dry run" : "Review send")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        dismiss()
                    }
                    .foregroundStyle(.white)
                    .opacity(model.isSending ? 0.32 : 1)
                    .disabled(model.isSending)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !review.rows.isEmpty {
                    ReviewSummaryBar(
                        review: review,
                        showsMovements: !movementsScroll,
                        isDryRun: model.settings.dryRun,
                        isSending: model.isSending,
                        isChecking: model.isCheckingYNAB
                    ) {
                        _ = Task {
                            await model.confirmSend()
                        }
                    }
                }
            }
            .interactiveDismissDisabled(model.isSending)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { sheetHeight = $0 }
        .background(alignment: .bottom) {
            // Measured apart from the card, so moving the amounts doesn't change the answer.
            MovementLines(review: review)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { movementsHeight = $0 }
                .padding(.horizontal, ReviewSummaryBar.inset * 2)
                .hidden()
                .accessibilityHidden(true)
        }
    }
}

/// Says why rows were taken out.
private struct RemovedRowsNotice: View {
    let review: SendReview

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(review.noticeTitle)
                    .font(.headline)
                Text(review.noticeText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: "checkmark.shield")
                .foregroundStyle(AppTheme.accent)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ReviewTransactionRow: View {
    let row: ReviewRow
    var note: String?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                ReviewRowDescription(row: row, note: note)
                Spacer()
                Text(verbatim: Money(cents: row.cents).signedDollars)
                    .font(.body.monospacedDigit())
            }
            VStack(alignment: .leading, spacing: 4) {
                ReviewRowDescription(row: row, note: note)
                Text(verbatim: Money(cents: row.cents).signedDollars)
                    .font(.body.monospacedDigit())
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            [
                row.payee, row.category, row.date.entryText(),
                row.coveredFrom.map { "Covered from \($0)" }, note
            ].compactMap { $0 }.joined(separator: ", ")
        )
        .accessibilityValue(Money(cents: row.cents).signedDollars)
    }
}

private struct ReviewRowDescription: View {
    let row: ReviewRow
    var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(row.payee)
            Text("\(row.category) · \(row.date.entryText())")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let saverName = row.coveredFrom {
                CoveredFromLabel(saverName: saverName)
            }
            if let note {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }
}

/// The card pinned at the bottom: what moves in YNAB, and Send.
private struct ReviewSummaryBar: View {
    static let inset: CGFloat = 16

    let review: SendReview
    /// False when the amounts are at the end of the list instead.
    let showsMovements: Bool
    let isDryRun: Bool
    let isSending: Bool
    let isChecking: Bool
    let confirm: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 20) {
            if showsMovements, review.hasMovements {
                MovementLines(review: review)
            }
            Button(buttonTitle) {
                confirm()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(AppTheme.standout)
            .foregroundStyle(.white)
            .disabled(isSending)
            .opacity(isSending ? 0.32 : 1)
            .frame(maxWidth: .infinity)
            .accessibilityHint(
                isDryRun
                    ? "Validates and reports this payload without sending"
                    : "Creates all reviewed transactions as one YNAB batch"
            )
        }
        // The card is dark in both appearances.
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .padding(Self.inset)
        .background(
            AppTheme.featureCard.opacity(0.98),
            in: RoundedRectangle(cornerRadius: 28, style: .continuous)
        )
        .padding(.horizontal, Self.inset)
        .padding(.bottom, 8)
    }

    private var buttonTitle: LocalizedStringKey {
        if isSending { return isChecking ? "Checking YNAB…" : "Sending…" }
        if !review.removed.isEmpty, !isDryRun { return "Send the other \(review.rows.count)" }
        if dynamicTypeSize.isAccessibilitySize {
            return isDryRun ? "Dry run" : "Send"
        }
        return isDryRun ? "Run dry run" : "Send to YNAB"
    }
}

/// How much each YNAB account will move by, as shown in the card with Send.
private struct MovementLines: View {
    let review: SendReview

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let movement = review.everydayMovement {
                MovementLine(movement: movement)
            }
            if !review.saverMovements.isEmpty {
                if review.everydayMovement != nil {
                    Divider()
                }
                Text("Savers in YNAB")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(review.saverMovements) { movement in
                    MovementLine(movement: movement)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The same lines as the last sections of the list, when the card has no room for them.
private struct MovementSections: View {
    let review: SendReview

    var body: some View {
        if let movement = review.everydayMovement {
            Section {
                MovementLine(movement: movement)
            }
        }
        if !review.saverMovements.isEmpty {
            Section {
                ForEach(review.saverMovements) { movement in
                    MovementLine(movement: movement)
                }
            } header: {
                Text("Savers in YNAB")
                    .accessibilityAddTraits(.isHeader)
            }
        }
    }
}

private struct MovementLine: View {
    let movement: ReviewMovement
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isLargeText = dynamicTypeSize.isAccessibilitySize
        let layout = isLargeText
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            Text(verbatim: movement.title)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            if !isLargeText { Spacer(minLength: 0) }
            Text(verbatim: Money(cents: movement.cents).dollars)
                .font(.headline.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(isLargeText ? 0.5 : 1)
                .fixedSize(horizontal: !isLargeText, vertical: false)
        }
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("Review · Dry run") {
    ReviewSheet(model: .dryRunFixturePreview(), review: .fixturePreview())
}
#endif
