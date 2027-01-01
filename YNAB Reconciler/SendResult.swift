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
    let cents: Int
    /// Nil when it isn't known.
    let previousCents: Int?

    /// The amount before, when there is a change to show.
    private var changedFromCents: Int? {
        previousCents == cents ? nil : previousCents
    }

    var previousText: String? {
        changedFromCents.map { "was \(Money(cents: $0).dollarsInText)" }
    }

    /// The amount now as a share of what it was. Nil when that says nothing: the amount before is
    /// unknown or wasn't above zero, or the amount went up.
    var remainingShare: Double? {
        guard let previousCents, previousCents > 0, cents <= previousCents else { return nil }
        return Double(max(cents, 0)) / Double(previousCents)
    }

    var spokenText: String {
        let now = "\(name), \(Money(cents: cents).spokenLeftToSpend)"
        guard let changedFromCents else { return now }
        let before = changedFromCents < 0
            ? "overspent by \(Money(cents: -changedFromCents).dollars)"
            : Money(cents: changedFromCents).dollars
        return "\(now), was \(before)"
    }
}

extension Money {
    /// What a category has left, for VoiceOver.
    var spokenLeftToSpend: String {
        cents < 0 ? "overspent by \(Money(cents: -cents).dollars)" : "\(dollars) left to spend"
    }

    /// The colour of what a category has left: grey at zero, orange when overspent.
    var leftToSpendStyle: AnyShapeStyle {
        if cents < 0 { return AnyShapeStyle(AppTheme.standout) }
        return cents == 0 ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary)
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
                        .padding(.leading, -16)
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
                VStack(alignment: .leading, spacing: 2) {
                    Text(category.name)
                    if category.cents < 0 {
                        Text("Overspent")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                if !isLargeText { Spacer(minLength: 0) }
                VStack(alignment: isLargeText ? .leading : .trailing, spacing: 2) {
                    Text(verbatim: Money(cents: category.cents).dollars)
                        .font(.title2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Money(cents: category.cents).leftToSpendStyle)
                    if let previous = category.previousText {
                        Text(previous)
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(isLargeText ? 0.5 : 1)
                .fixedSize(horizontal: !isLargeText, vertical: false)
            }
            if let share = category.remainingShare {
                RemainingBar(share: share)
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

    var body: some View {
        Capsule()
            .fill(.white.opacity(0.15))
            .overlay {
                GeometryReader { proxy in
                    Capsule()
                        .fill(AppTheme.suggestion)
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
        CategoryChange(id: "a", name: "Groceries", cents: 26_580, previousCents: 35_000),
        CategoryChange(id: "b", name: "Eating out", cents: 2_150, previousCents: 6_250),
        CategoryChange(id: "c", name: "Fuel", cents: -1_200, previousCents: 4_500)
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
