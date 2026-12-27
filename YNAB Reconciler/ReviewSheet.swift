import SwiftUI
import TransactionKit

struct ReviewSheet: View {
    let model: ReconcileViewModel
    /// The review the sheet was opened with, still shown while it closes after a send.
    private let opened: SendReview
    @Environment(\.dismiss) private var dismiss

    init(model: ReconcileViewModel, review: SendReview) {
        self.model = model
        opened = review
    }

    /// The check before sending can replace the review while the sheet is open.
    private var review: SendReview { model.review ?? opened }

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
                ReviewSummaryBar(
                    totalCents: review.totalCents,
                    outstandingCents: review.outstandingAfterCents,
                    isDryRun: model.settings.dryRun,
                    isSending: model.isSending,
                    isChecking: model.isCheckingYNAB,
                    rowCount: review.rows.count,
                    hasRemovedRows: !review.removed.isEmpty
                ) {
                    _ = Task {
                        await model.confirmSend()
                    }
                }
            }
            .interactiveDismissDisabled(model.isSending)
        }
    }
}

/// Says why rows were taken out, and that nothing has gone to YNAB yet.
private struct RemovedRowsNotice: View {
    let review: SendReview

    private var title: String {
        let count = review.alreadyInYNABCount
        guard count > 0 else { return "The list has changed" }
        return "\(SendReview.transactionCount(count)) \(count == 1 ? "is" : "are") already in YNAB"
    }

    private var text: String {
        switch review.alreadyInYNABCount {
        case 0:
            "Something changed in YNAB after your last refresh. Nothing has been sent yet."
        case 1:
            "It was added after your last refresh, so it won't be sent again. Nothing has been sent yet."
        default:
            "They were added after your last refresh, so they won't be sent again. Nothing has been sent yet."
        }
    }

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                Text(text)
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
                ReviewRowDescription(payee: row.payee, category: row.category, date: row.date, note: note)
                Spacer()
                Text(verbatim: Money(cents: row.cents).dollars)
                    .font(.body.monospacedDigit())
            }
            VStack(alignment: .leading, spacing: 4) {
                ReviewRowDescription(payee: row.payee, category: row.category, date: row.date, note: note)
                Text(verbatim: Money(cents: row.cents).dollars)
                    .font(.body.monospacedDigit())
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            [row.date.description, row.payee, row.category, note].compactMap { $0 }.joined(separator: ", ")
        )
        .accessibilityValue(Money(cents: row.cents).dollars)
    }
}

private struct ReviewRowDescription: View {
    let payee: String
    let category: String
    let date: LocalDate
    var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(payee)
            Text(category)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(date.description)
                .font(.caption)
                .foregroundStyle(.secondary)
            if let note {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }
}

private struct ReviewSummaryBar: View {
    let totalCents: Int
    let outstandingCents: Int
    let isDryRun: Bool
    let isSending: Bool
    let isChecking: Bool
    let rowCount: Int
    let hasRemovedRows: Bool
    let confirm: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 10) {
            if dynamicTypeSize.isAccessibilitySize {
                HStack(alignment: .top) {
                    ReviewTotal(title: "YNAB move", cents: totalCents)
                    Spacer()
                    ReviewTotal(title: "Afterwards", cents: outstandingCents)
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        ReviewTotal(title: "YNAB will move", cents: totalCents)
                        Spacer()
                        ReviewTotal(title: "Outstanding afterwards", cents: outstandingCents)
                    }
                    VStack(alignment: .leading) {
                        ReviewTotal(title: "YNAB will move", cents: totalCents)
                        ReviewTotal(title: "Outstanding afterwards", cents: outstandingCents)
                    }
                }
            }
            if rowCount > 0 {
                Button(buttonTitle) {
                    confirm()
                }
                    .padding(.top, 20)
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
        }
        .padding()
        .background(
            AppTheme.featureCard.opacity(0.98),
            in: RoundedRectangle(cornerRadius: 28, style: .continuous)
        )
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    private var buttonTitle: LocalizedStringKey {
        if isSending { return isChecking ? "Checking YNAB…" : "Sending…" }
        if hasRemovedRows, !isDryRun { return "Send the other \(rowCount)" }
        if dynamicTypeSize.isAccessibilitySize {
            return isDryRun ? "Dry run" : "Send"
        }
        return isDryRun ? "Run dry run" : "Send to YNAB"
    }
}

private struct ReviewTotal: View {
    let title: LocalizedStringKey
    let cents: Int
    var compact = false

    var body: some View {
        Group {
            if compact {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                    Spacer()
                    Text(verbatim: Money(cents: cents).dollars)
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            } else {
                VStack(alignment: .leading) {
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                    Text(verbatim: Money(cents: cents).dollars)
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("Review · Dry run") {
    ReviewSheet(model: .dryRunFixturePreview(), review: .fixturePreview())
}
#endif
