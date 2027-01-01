import Networking
import SwiftUI
import TransactionKit

/// What the review shows after a send: what each category it used has left now.
struct SendResult: Equatable {
    /// As in the review's header.
    let count: Int
    /// In the order of the review, each once.
    let categories: [CategoryChange]

    var title: String { "\(count) sent" }
}

/// What a category has left after a send, and what it had before.
struct CategoryChange: Identifiable, Equatable {
    let id: String
    let name: String
    let balance: YNABCategoryBalance
    /// Nil when it isn't known.
    let previousCents: Int?

    /// The amount now as a share of what it was. Nil when that says nothing: the amount before is
    /// unknown or wasn't above zero, or the amount went up.
    var remainingShare: Double? {
        guard let previousCents, previousCents > 0, balance.cents <= previousCents else { return nil }
        return Double(max(balance.cents, 0)) / Double(previousCents)
    }

    var spokenText: String {
        let now = "\(name), \(balance.spokenText)"
        guard let previousCents, previousCents != balance.cents else { return now }
        let before = previousCents < 0
            ? "overspent by \(Money(cents: -previousCents).dollars)"
            : Money(cents: previousCents).dollars
        return "\(now), was \(before)"
    }
}

/// The review card once everything in it has arrived in YNAB.
struct SendResultView: View {
    let result: SendResult
    let done: () -> Void
    @AccessibilityFocusState private var isTitleFocused: Bool

    var body: some View {
        List {
            Section {
                ForEach(result.categories) { category in
                    CategoryChangeRow(category: category)
                }
                .appCardRows()
            } header: {
                VStack(alignment: .leading, spacing: 20) {
                    // Not a navigation title, which VoiceOver can't be moved to.
                    Text(result.title)
                        .font(.largeTitle.bold())
                        .foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($isTitleFocused)
                        .padding(.leading, -20)
                    Text("Left to spend")
                        .accessibilityAddTraits(.isHeader)
                }
                .padding(.top, 32)
            }
        }
        .appListSurface()
        .safeAreaInset(edge: .bottom) {
            Button("Done", action: done)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(AppTheme.standout)
                .foregroundStyle(.white)
                .padding(.vertical, 8)
        }
        .task { isTitleFocused = true }
    }
}

private struct CategoryChangeRow: View {
    let category: CategoryChange
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isLargeText = dynamicTypeSize.isAccessibilitySize
        let layout = isLargeText
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        VStack(alignment: .leading, spacing: 10) {
            layout {
                Text(category.name)
                if !isLargeText { Spacer(minLength: 0) }
                AmountChip(balance: category.balance, isLarge: true)
            }
            if let share = category.remainingShare {
                RemainingBar(share: share, color: category.balance.state.background)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(category.spokenText)
    }
}

/// How much of the amount before is still there.
private struct RemainingBar: View {
    let share: Double
    let color: Color

    var body: some View {
        Capsule()
            .fill(.white.opacity(0.15))
            .overlay {
                GeometryReader { proxy in
                    Capsule()
                        .fill(color)
                        .frame(width: proxy.size.width * share)
                }
            }
            .clipShape(Capsule())
            .frame(height: 6)
            .accessibilityHidden(true)
    }
}

#if DEBUG
private extension SendResult {
    static let preview = SendResult(count: 3, categories: [
        CategoryChange(id: "a", name: "Groceries", balance: YNABCategoryBalance(cents: 26_580, isUnderfunded: false), previousCents: 35_000),
        CategoryChange(id: "b", name: "Eating out", balance: YNABCategoryBalance(cents: 2_150, isUnderfunded: true), previousCents: 6_250),
        CategoryChange(id: "c", name: "Fuel", balance: YNABCategoryBalance(cents: -1_200, isUnderfunded: false), previousCents: 4_500)
    ])
}

#Preview("Send result") {
    SendResultView(result: .preview) {}
}

#Preview("Send result · AX5") {
    SendResultView(result: .preview) {}
        .environment(\.dynamicTypeSize, .accessibility5)
}
#endif
