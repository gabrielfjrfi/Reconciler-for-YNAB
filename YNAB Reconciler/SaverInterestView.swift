import SwiftUI
import TransactionKit

/// The payments behind the main screen's "Saver interest" row, each with its category.
struct SaverInterestView: View {
    let model: ReconcileViewModel

    var body: some View {
        List {
            Section {
                ForEach(model.interestToEnter) { payment in
                    InterestPaymentRow(model: model, payment: payment)
                }
            } footer: {
                Text("Each is entered in the Saver's own YNAB account.")
            }
            .appCardRows()
        }
        .appListSurface()
        .navigationTitle("Saver interest")
    }
}

private struct InterestPaymentRow: View {
    let model: ReconcileViewModel
    let payment: ActionRow
    @State private var isChoosingCategory = false

    var body: some View {
        Button {
            isChoosingCategory = true
        } label: {
            ActionRowLabel(
                row: payment,
                line: model.interestLine(for: [payment]),
                title: payment.interest?.saverName
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the YNAB category list")
        .sheet(isPresented: $isChoosingCategory) {
            CategoryPickerView(model: model, row: payment)
        }
    }
}

#if DEBUG
#Preview("Saver interest") {
    NavigationStack {
        SaverInterestView(model: .sharedAccountLaunch(linked: true, saverInterest: .rows))
    }
}

#Preview("Saver interest · Needs a category · AX5") {
    NavigationStack {
        SaverInterestView(model: .sharedAccountLaunch(linked: true, saverInterest: .problems))
    }
    .environment(\.dynamicTypeSize, .accessibility5)
}
#endif
