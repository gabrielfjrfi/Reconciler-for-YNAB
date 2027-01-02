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

    /// What the send changed. Nil when nothing did or the amount before isn't known.
    var changeCents: Int? {
        guard let previousCents, previousCents != balance.cents else { return nil }
        return balance.cents - previousCents
    }

    /// How full the bar is while the row shows this amount: a share of the larger of before and now,
    /// so money in fills it. Nil when that says nothing: the amount before is unknown, or neither is
    /// above zero.
    func barShare(showing cents: Int) -> Double? {
        guard let previousCents else { return nil }
        let full = max(previousCents, balance.cents)
        guard full > 0 else { return nil }
        return Double(max(cents, 0)) / Double(full)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The card's, not a row's, so that a row scrolled into view later doesn't start again.
    @State private var appearedAt: Date?
    @State private var isStill = false

    var body: some View {
        TimelineView(.animation(paused: isStill || reduceMotion)) { context in
            card(elapsed: elapsed(at: context.date))
        }
        .onAppear {
            if appearedAt == nil { appearedAt = .now }
        }
        .task {
            isTitleFocused = true
            try? await Task.sleep(for: .seconds(SentAmountMotion.duration))
            if !Task.isCancelled { isStill = true }
        }
    }

    private func elapsed(at date: Date) -> TimeInterval {
        if isStill || reduceMotion { return SentAmountMotion.duration }
        return appearedAt.map { date.timeIntervalSince($0) } ?? 0
    }

    private func card(elapsed: TimeInterval) -> some View {
        List {
            Section {
                ForEach(result.categories) { category in
                    CategoryChangeRow(category: category, elapsed: elapsed)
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
    }
}

private struct CategoryChangeRow: View {
    let category: CategoryChange
    /// Seconds since the card appeared.
    let elapsed: TimeInterval
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let previousCents = category.previousCents ?? category.balance.cents
        let motion = SentAmountMotion(from: previousCents, to: category.balance.cents, elapsed: elapsed)
        let shown = category.balance.showing(motion.cents)
        let isLargeText = dynamicTypeSize.isAccessibilitySize
        let layout = isLargeText
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        VStack(alignment: .leading, spacing: 10) {
            layout {
                Text(category.name)
                if !isLargeText { Spacer(minLength: 0) }
                MovingAmount(
                    previous: category.balance.showing(previousCents),
                    shown: shown,
                    now: category.balance,
                    // No room for it beside the amount at the largest sizes.
                    changeCents: isLargeText ? nil : category.changeCents,
                    motion: motion,
                    growsFromLeading: isLargeText
                )
            }
            if let share = category.barShare(showing: motion.cents) {
                RemainingBar(share: share, color: shown.state.background)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(category.spokenText)
    }
}

private extension YNABCategoryBalance {
    /// The same category on the way to this amount.
    func showing(_ cents: Int) -> YNABCategoryBalance {
        YNABCategoryBalance(cents: cents, isUnderfunded: isUnderfunded)
    }
}

/// The amount's chip on its way from before to now, and the gray one with what changed.
private struct MovingAmount: View {
    let previous: YNABCategoryBalance
    let shown: YNABCategoryBalance
    let now: YNABCategoryBalance
    /// Nil for no gray chip.
    let changeCents: Int?
    let motion: SentAmountMotion
    let growsFromLeading: Bool

    var body: some View {
        // In the order that the layout expects.
        MovingAmountLayout(
            progress: motion.progress,
            grayDistance: motion.grayDistance,
            growsFromLeading: growsFromLeading
        ) {
            AmountChipLabel(balance: previous).hidden()
            AmountChipLabel(balance: now).hidden()
            Capsule().fill(shown.state.background)
            AmountChipLabel(balance: shown)
            if let changeCents {
                Text(verbatim: Money(cents: changeCents).signedDollars)
                    .foregroundStyle(AppTheme.changeText)
                    .amountChipText()
                    .background(AppTheme.empty, in: Capsule())
                    .offset(y: -16 * motion.grayLift)
                    .opacity(motion.grayOpacity)
                    .zIndex(-1)
            }
        }
    }
}

/// Takes the room of the final chip from the start, so that nothing around it ever moves. A wider
/// chip before, and the gray one, reach over the end of the name.
///
/// Subviews: the texts before and now (only measured), the chip's colour, its text, and the gray
/// chip if there is one.
private struct MovingAmountLayout: Layout {
    let progress: Double
    let grayDistance: Double
    let growsFromLeading: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews[1].sizeThatFits(proposal)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let before = subviews[0].sizeThatFits(proposal).width
        let now = subviews[1].sizeThatFits(proposal).width
        // Evenly, so that it doesn't jump when the amount loses a digit.
        let width = before + (now - before) * progress
        let chip = CGRect(
            x: growsFromLeading ? bounds.minX : bounds.maxX - width,
            y: bounds.minY, width: width, height: bounds.height
        )
        let center = CGPoint(x: chip.midX, y: chip.midY)

        subviews[0].place(at: center, anchor: .center, proposal: proposal)
        subviews[1].place(at: center, anchor: .center, proposal: proposal)
        subviews[2].place(at: chip.origin, proposal: ProposedViewSize(chip.size))
        subviews[3].place(at: center, anchor: .center, proposal: proposal)
        if subviews.count > 4 {
            let right = bounds.maxX - grayDistance * (max(before, now) + 8)
            subviews[4].place(at: CGPoint(x: right, y: bounds.midY), anchor: .trailing, proposal: .unspecified)
        }
    }

    func explicitAlignment(
        of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) -> CGFloat? {
        bounds.minY + subviews[1].dimensions(in: proposal)[guide]
    }
}

/// How much of the larger of before and now there is.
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
    static let preview = SendResult(count: 4, categories: [
        CategoryChange(id: "a", name: "Groceries", balance: YNABCategoryBalance(cents: 26_580, isUnderfunded: false), previousCents: 35_000),
        CategoryChange(id: "b", name: "Eating out", balance: YNABCategoryBalance(cents: 2_150, isUnderfunded: true), previousCents: 6_250),
        CategoryChange(id: "c", name: "Fuel", balance: YNABCategoryBalance(cents: -1_200, isUnderfunded: false), previousCents: 4_500),
        CategoryChange(id: "d", name: "Power", balance: YNABCategoryBalance(cents: 6_500, isUnderfunded: false), previousCents: -1_500)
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
