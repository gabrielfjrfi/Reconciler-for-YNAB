import Networking
import SwiftUI
import TransactionKit

/// What a category's amount means, as YNAB colours it.
enum CategoryAmountState: CaseIterable {
    case overspent, underfunded, empty, funded

    init(_ balance: YNABCategoryBalance) {
        if balance.cents < 0 {
            self = .overspent
        } else if balance.isUnderfunded {
            self = .underfunded
        } else {
            self = balance.cents == 0 ? .empty : .funded
        }
    }

    var background: Color {
        switch self {
        case .overspent: AppTheme.overspent
        case .underfunded: AppTheme.underfunded
        case .empty: AppTheme.empty
        case .funded: AppTheme.funded
        }
    }

    var text: Color {
        switch self {
        case .overspent: AppTheme.overspentText
        case .underfunded: AppTheme.underfundedText
        case .empty: AppTheme.emptyText
        case .funded: AppTheme.fundedText
        }
    }
}

extension YNABCategoryBalance {
    var state: CategoryAmountState { CategoryAmountState(self) }

    /// For VoiceOver.
    var spokenText: String {
        let amount = cents < 0
            ? "overspent by \(Money(cents: -cents).dollars)"
            : "\(Money(cents: cents).dollars) left to spend"
        return state == .underfunded ? "\(amount), underfunded" : amount
    }
}

/// What a category has left, on the colour YNAB gives it. VoiceOver text is the row's.
struct AmountChip: View {
    let balance: YNABCategoryBalance

    var body: some View {
        AmountChipLabel(balance: balance)
            .background(balance.state.background, in: Capsule())
    }
}

/// The chip without its colour behind it.
struct AmountChipLabel: View {
    let balance: YNABCategoryBalance
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    var body: some View {
        label
            .foregroundStyle(balance.state.text)
            .amountChipText()
    }

    private var label: Text {
        let amount = Money(cents: balance.cents).dollars
        guard differentiateWithoutColor, balance.state == .underfunded else { return Text(verbatim: amount) }
        // In the text, so that both shrink together.
        return Text("\(Image(systemName: "exclamationmark.circle.fill")) \(amount)")
    }
}

private struct AmountChipTextModifier: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        let isLargeText = dynamicTypeSize.isAccessibilitySize
        content
            .font(.callout.weight(.medium))
            .monospacedDigit()
            .lineLimit(1)
            // Only the longest amounts at the largest sizes need it.
            .minimumScaleFactor(isLargeText ? 0.5 : 1)
            .fixedSize(horizontal: !isLargeText, vertical: false)
            .padding(.horizontal, 9)
            .padding(.vertical, 2)
    }
}

extension View {
    /// The size of every amount chip, without its colours.
    func amountChipText() -> some View {
        modifier(AmountChipTextModifier())
    }
}

#if DEBUG
#Preview("Amount chips") {
    VStack(alignment: .trailing, spacing: 12) {
        ForEach([35_000, 0, -1_840], id: \.self) { cents in
            ForEach([false, true], id: \.self) { isUnderfunded in
                AmountChip(balance: YNABCategoryBalance(cents: cents, isUnderfunded: isUnderfunded))
            }
        }
    }
    .padding()
    .background(AppTheme.card)
}
#endif
