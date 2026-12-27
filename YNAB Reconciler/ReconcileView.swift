import SwiftUI
import TransactionKit

struct ReconcileView: View {
    @Bindable var model: ReconcileViewModel
    /// Leaves sample mode; only used when `model.isSampleMode`.
    var exitSampleMode: () -> Void = {}
    @State private var celebrationID: UUID?

    var body: some View {
        NavigationStack {
            List {
                if model.isSampleMode {
                    Section {
                        SampleDataBanner(exit: exitSampleMode)
                    }
                    .listRowBackground(AppTheme.featureCard.opacity(0.98))
                } else if model.isUsingReviewDemo {
                    Section {
                        ReviewDemoLabel()
                    }
                    .listRowBackground(AppTheme.featureCard.opacity(0.98))
                }
                Group {
                    if let reconciliation = model.reconciliation {
                    Section {
                        BalanceSummaryView(
                            totals: reconciliation.totals,
                            accountBalances: model.accountBalances
                        )
                    }
                    .listRowBackground(AppTheme.featureCard.opacity(0.98))
                    if let question = model.sharedAccountQuestion {
                        Section {
                            SharedAccountCard(question: question) { apply in
                                withAnimation {
                                    model.answerSharedAccountQuestion(apply: apply)
                                }
                            }
                        }
                        .listRowBackground(AppTheme.featureCard.opacity(0.98))
                    }
                    if let warning = model.balanceWarning {
                        Section {
                            Text(warning)
                                .foregroundStyle(.red)
                                .accessibilityLabel("Balance warning: \(warning)")
                        }
                    }
                    StatusSection(model: model)
                    if model.hasRowsNeedingAction {
                        Section {
                            SendSelectionSummaryView(
                                selectedCount: model.selectedSendCount
                            )
                        }
                        .listRowBackground(AppTheme.featureCard.opacity(0.98))
                    }
                    if model.lastRefreshHadNoDiscrepancies {
                        Text("No gap between UP and YNAB.")
                            .font(.body)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .multilineTextAlignment(.center)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                    let groups = model.actionGroups.filter { !$0.rows.isEmpty }
                    ForEach(groups.filter { $0.id != .sent }) { group in
                        ActionGroupSection(group: group, model: model) { row in
                            RowDetailView(model: model, row: row)
                        }
                    }
                    let saverBalances = model.saverBalances
                    if !saverBalances.isEmpty {
                        SaverBalancesSection(balances: saverBalances, model: model)
                    }
                    ForEach(groups.filter { $0.id == .sent }) { group in
                        SentHistorySection(group: group)
                    }
                    } else {
                        VStack(spacing: 8) {
                            VStack(spacing: 2) {
                                Text("Ready to reconcile")
                                    .font(.title2)
                                    .fontWeight(.semibold)
                                Text(model.readyCardDateLine)
                            }
                            // The sign-in prompt below is the one instruction while it shows.
                            if !model.showsYNABSignInPrompt {
                                Text(model.needsSetup
                                    ? "Add credentials in Settings, then pull down to refresh."
                                    : "Pull down to refresh.")
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                    .padding(.top, 8)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical)
                        StatusSection(model: model)
                    }
                }
                if let caption = model.startDateCaption {
                    Section {
                        StartDateCaption(text: caption)
                    }
                }
            }
            .appListSurface()
            .toolbarBackground(.hidden, for: .tabBar)
            .navigationTitle("Reconcile")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Review") {
                        guard model.canReview else { return }
                        model.prepareReview()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.standout)
                    .foregroundStyle(.white)
                    .disabled(!model.canReview)
                    .allowsHitTesting(model.canReview)
                    .opacity(model.canReview ? 1 : 0.32)
                    .accessibilityHint("Reviews selected transactions before sending")
                }
            }
            .appPullToRefresh(
                isRefreshing: model.isRefreshing,
                lastRefreshDate: model.lastRefreshDate,
                refresh: model.refresh
            )
            .overlay {
                ZStack {
                    if let celebrationID {
                        ReconciliationCelebrationView {
                            self.celebrationID = nil
                        }
                        .id(celebrationID)
                        .transition(.opacity)
                    }

                    if model.isRefreshing {
                        ZStack {
                            Color.black.opacity(0.75)
                                .ignoresSafeArea()

                            RefreshStatusModal(
                                message: model.refreshProgress?.message ?? "Refreshing…",
                                percentComplete: model.refreshProgress?.percentComplete,
                                cancel: model.cancelRefresh
                            )
                            .padding(.horizontal, 32)
                        }
                        .transition(.opacity)
                    }
                }
            }
            .animation(.easeInOut(duration: 0.2), value: model.isRefreshing)
            .onChange(of: model.lastRefreshDate) { _, newValue in
                guard newValue != nil, model.hasNoDiscrepancies else { return }
                celebrationID = UUID()
            }
            .sheet(item: $model.review) { review in
                ReviewSheet(model: model, review: review)
            }
        }
    }
}

/// Refresh failures and the YNAB sign-in prompt. Shown both with results on screen and
/// on the "Ready to reconcile" card, so a failed refresh is never silent.
private struct StatusSection: View {
    let model: ReconcileViewModel

    var body: some View {
        if model.showsYNABSignInPrompt {
            Section {
                if let message = model.statusMessage, message != ReconcileViewModel.signInRequiredMessage {
                    Label(message, systemImage: "info.circle")
                        .foregroundStyle(.secondary)
                }
                Label(ReconcileViewModel.signInRequiredMessage, systemImage: "info.circle")
                    .foregroundStyle(.secondary)
                Button("Sign in with YNAB") {
                    Task {
                        await model.signInToYNAB()
                        // A cancelled or failed sign-in leaves the state as it was: no refresh.
                        if case .signedIn = model.ynabSignInState {
                            await model.refresh()
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.standout)
                .foregroundStyle(.white)
            }
        } else if let message = model.statusMessage {
            Section {
                Label(message, systemImage: "info.circle")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Asks once whether the selected Up account is shared, when Up and the setting disagree.
private struct SharedAccountCard: View {
    let question: SharedAccountQuestion
    /// True applies the change, false keeps the setting as it is.
    let answer: (Bool) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var title: String {
        switch question {
        case .turnOn: "Is this a shared account?"
        case .turnOff: "Turn off Shared account?"
        }
    }

    private var text: String {
        switch question {
        case let .turnOn(name):
            "Up says \(name) is a joint account. With Shared account on, the app never halves a purchase or treats money in as a repayment."
        case let .turnOff(name):
            "Up says \(name) is a personal account. Turn it off if a partner pays you back their half."
        }
    }

    private var buttonTitles: (apply: String, keep: String) {
        switch question {
        case .turnOn: ("Turn on", "Not now")
        case .turnOff: ("Turn off", "Keep it on")
        }
    }

    var body: some View {
        let buttonLayout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 12))
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: "person.2.fill")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            buttonLayout {
                Button(buttonTitles.apply) { answer(true) }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.standout)
                    .foregroundStyle(.white)
                Button(buttonTitles.keep) { answer(false) }
                    .buttonStyle(.bordered)
                    .foregroundStyle(.white)
            }
            Text("You can change this in Settings.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

/// Each Saver's balance in Up beside its YNAB account. Information only: nothing here is sent.
private struct SaverBalancesSection: View {
    let balances: [SaverBalance]
    let model: ReconcileViewModel

    var body: some View {
        Section {
            ForEach(balances) { balance in
                if balance.status == .unlinked {
                    CardNavigationLink {
                        SaverLinksView(model: model)
                    } label: {
                        SaverBalanceRow(balance: balance)
                    }
                    .accessibilityHint("Opens Saver links")
                } else {
                    SaverBalanceRow(balance: balance)
                }
            }
        } header: {
            HStack {
                Text("Savers")
                Text("\(balances.count)")
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        } footer: {
            Text("Balances now, in Up and in YNAB.")
        }
        .appCardRows()
    }
}

private struct SaverBalanceRow: View {
    let balance: SaverBalance
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var status: (text: String, icon: String?, color: Color) {
        switch balance.status {
        case .matches:
            ("Matches", "checkmark", .green)
        case let .matchesAfterTransfers(count):
            ("Matches after \(count) \(count == 1 ? "transfer" : "transfers")", "arrow.left.arrow.right", AppTheme.accent)
        case .matchesAfterRefresh:
            ("Matches after the next refresh", "arrow.left.arrow.right", AppTheme.accent)
        case let .moreInUp(cents):
            ("\(Money(cents: cents).dollars) more in Up", nil, .orange)
        case let .moreInYNAB(cents):
            ("\(Money(cents: cents).dollars) more in YNAB", nil, .orange)
        case .unlinked:
            ("Link Saver", nil, .orange)
        }
    }

    var body: some View {
        let isLargeText = dynamicTypeSize.isAccessibilitySize
        let layout = isLargeText
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        let status = status

        VStack(alignment: .leading, spacing: 4) {
            layout {
                Text(balance.name)
                if !isLargeText { Spacer() }
                HStack(spacing: 4) {
                    if let icon = status.icon {
                        Image(systemName: icon)
                            .imageScale(.small)
                            .accessibilityHidden(true)
                    }
                    Text(status.text)
                        .multilineTextAlignment(isLargeText ? .leading : .trailing)
                    if balance.status == .unlinked {
                        Image(systemName: "chevron.right")
                            .imageScale(.small)
                            .accessibilityHidden(true)
                    }
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(status.color)
            }
            if let balances = balance.balances {
                layout {
                    Text("Up \(Money(cents: balances.upCents).dollars)")
                    if !isLargeText { Spacer() }
                    Text("YNAB \(Money(cents: balances.ynabCents).dollars)")
                }
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// The subtle last row showing which start date the reconciliation uses.
/// Marks sample mode at the top of Reconcile, with the way out.
private struct SampleDataBanner: View {
    let exit: () -> Void

    var body: some View {
        HStack {
            Label("Sample data", systemImage: "testtube.2")
                .font(.headline)
            Spacer()
            Button("Exit", action: exit)
                .buttonStyle(.bordered)
        }
    }
}

/// Marks that Up data is the built-in demo for the App Review token. No way out here:
/// changing the Up token in Settings switches back to real Up data.
private struct ReviewDemoLabel: View {
    var body: some View {
        Label("Demo Up data (review token)", systemImage: "testtube.2")
            .font(.headline)
    }
}

private struct StartDateCaption: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .center)
            .multilineTextAlignment(.center)
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .accessibilityLabel(text)
    }
}

private struct ReconciliationCelebrationView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let onFinished: () -> Void
    private let startedAt = Date()

    var body: some View {
        Group {
            if !reduceMotion {
                TimelineView(.animation) { timeline in
                    Canvas { context, size in
                        let elapsed = timeline.date.timeIntervalSince(startedAt)
                        drawConfetti(in: &context, size: size, elapsed: elapsed)
                    }
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .task {
            try? await Task.sleep(for: .seconds(reduceMotion ? 0.1 : 4.5))
            onFinished()
        }
    }

    private func drawConfetti(
        in context: inout GraphicsContext,
        size: CGSize,
        elapsed: TimeInterval
    ) {
        for particle in ConfettiParticle.all {
            let age = elapsed - particle.delay
            guard age >= 0, age <= 4.5 else { continue }

            let x = size.width / 2
                + particle.horizontalVelocity * age
                + sin(age * 4 + particle.phase) * 12
            let y = size.height + 12
                - particle.upwardVelocity * age
                + 0.5 * 420 * age * age
            let opacity = age > 3.8 ? max(0, (4.5 - age) / 0.7) : 1
            let rect = CGRect(
                x: x - particle.width / 2,
                y: y - particle.height / 2,
                width: particle.width,
                height: particle.height
            )

            var path = Path()
            if particle.id.isMultiple(of: 3) {
                path.addEllipse(in: rect)
            } else {
                path.addRect(rect)
            }
            context.fill(path, with: .color(particle.color.opacity(opacity)))
        }
    }
}

private struct ConfettiParticle: Identifiable {
    let id: Int
    let color: Color
    let horizontalVelocity: Double
    let upwardVelocity: Double
    let delay: Double
    let width: Double
    let height: Double
    let phase: Double

    static let all: [ConfettiParticle] = {
        let colors: [Color] = [
            AppTheme.standout,
            AppTheme.accent,
            .green,
            .yellow,
            .pink,
            .cyan
        ]
        return (0..<72).map { index in
            let horizontalSeed = (index * 73) % 101
            let verticalSeed = (index * 47) % 101
            let sizeSeed = (index * 29) % 5
            return ConfettiParticle(
                id: index,
                color: colors[index % colors.count],
                horizontalVelocity: Double(horizontalSeed - 50) * 3.2,
                upwardVelocity: 560 + Double(verticalSeed) * 3.1,
                delay: Double(index % 12) * 0.018,
                width: 5 + Double(sizeSeed),
                height: 9 + Double((sizeSeed + 2) % 5),
                phase: Double(index) * 0.71
            )
        }
    }()
}

private struct PullToRefreshModifier: ViewModifier {
    private let triggerDistance: CGFloat = 300
    private let indicatorStartDistance: CGFloat = 100

    @GestureState private var pullDistance: CGFloat = 0
    @State private var isAtTop = true

    let isRefreshing: Bool
    let lastRefreshDate: Date?
    let refresh: () async -> Void

    func body(content: Content) -> some View {
        content
            .scrollBounceBehavior(.always)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y <= -geometry.contentInsets.top + 1
            } action: { _, newValue in
                isAtTop = newValue
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 1)
                    .updating($pullDistance) { value, distance, _ in
                        guard isAtTop, !isRefreshing else { return }
                        distance = max(0, value.translation.height)
                    }
                    .onEnded { value in
                        guard isAtTop,
                              !isRefreshing,
                              value.translation.height >= triggerDistance else { return }
                        Task {
                            await refresh()
                        }
                    }
            )
            .overlay(alignment: .top) {
                if !isRefreshing, pullDistance > indicatorStartDistance {
                    PullRefreshIndicator(
                        progress: min(
                            max(
                                (pullDistance - indicatorStartDistance)
                                    / (triggerDistance - indicatorStartDistance),
                                0
                            ),
                            1
                        ),
                        lastRefreshDate: lastRefreshDate
                    )
                    .offset(y: -55)
                    .allowsHitTesting(false)
                }
            }
            .accessibilityScrollAction { edge in
                guard edge == .top, !isRefreshing else { return }
                Task {
                    await refresh()
                }
            }
    }
}

private extension View {
    func appPullToRefresh(
        isRefreshing: Bool,
        lastRefreshDate: Date?,
        refresh: @escaping () async -> Void
    ) -> some View {
        modifier(
            PullToRefreshModifier(
                isRefreshing: isRefreshing,
                lastRefreshDate: lastRefreshDate,
                refresh: refresh
            )
        )
    }
}

private struct PullRefreshIndicator: View {
    let progress: CGFloat
    let lastRefreshDate: Date?

    private var isReady: Bool {
        progress >= 1
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .stroke(.white.opacity(0.18), lineWidth: 3)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(AppTheme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: "arrow.down")
                    .font(.caption.bold())
                    .foregroundStyle(.white)
                    .rotationEffect(.degrees(isReady ? 180 : 0))
            }
            .frame(width: 30, height: 30)

            VStack(alignment: .leading, spacing: 2) {
                Text(isReady ? "Release to refresh" : "Pull to refresh")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Text(lastRefreshText)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .opacity(min(1, progress * 2))
        .shadow(color: .black.opacity(0.45), radius: 4, y: 2)
        .animation(.easeOut(duration: 0.16), value: isReady)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isReady ? "Release to refresh" : "Pull to refresh")
        .accessibilityValue(lastRefreshText)
    }

    private var lastRefreshText: String {
        guard let lastRefreshDate else { return "Not refreshed yet" }
        return "Last refreshed \(lastRefreshDate.formatted(date: .abbreviated, time: .shortened))"
    }
}

private struct RefreshStatusModal: View {
    let message: String
    let percentComplete: Int?
    let cancel: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 10) {
                if percentComplete == nil {
                    ProgressView()
                        .tint(.white)
                }

                Text(message)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .layoutPriority(1)
            }

            if let percentComplete {
                ProgressView(value: Double(percentComplete), total: 100)
                    .progressViewStyle(.linear)
                    .tint(AppTheme.accent)
                    .accessibilityValue("\(percentComplete) percent")
            }

            Button(action: cancel) {
                Text("Cancel refresh")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .foregroundStyle(.white)
            .accessibilityLabel("Cancel refresh")
        }
        .padding(28)
        .frame(maxWidth: 500, minHeight: 180)
        .background(AppTheme.featureCard, in: RoundedRectangle(cornerRadius: 22))
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .stroke(.white.opacity(0.14), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.45), radius: 24, y: 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Refresh in progress")
        .accessibilityValue(message)
    }
}

private struct SendSelectionSummaryView: View {
    let selectedCount: Int

    var body: some View {
        Label("\(selectedCount) selected", systemImage: "checkmark.circle")
        .accessibilityElement(children: .combine)
    }
}

private struct BalanceSummaryView: View {
    let totals: ReconciliationTotals
    let accountBalances: AccountBalances?

    private var upCents: Int {
        accountBalances?.upCents ?? totals.upTotalCents
    }

    private var ynabCents: Int {
        accountBalances?.ynabCents ?? totals.ynabTotalCents
    }

    private var differenceCents: Int {
        accountBalances?.differenceCents ?? totals.gapCents
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top) {
                BalanceValueView(title: "Up", cents: upCents)
                Spacer()
                BalanceValueView(title: "YNAB", cents: ynabCents)
                Spacer()
                BalanceValueView(title: "Difference", cents: differenceCents, emphasized: true)
            }
            VStack(alignment: .leading) {
                BalanceValueView(title: "Up", cents: upCents)
                BalanceValueView(title: "YNAB", cents: ynabCents)
                BalanceValueView(title: "Difference", cents: differenceCents, emphasized: true)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

private struct BalanceValueView: View {
    let title: LocalizedStringKey
    let cents: Int
    var emphasized = false

    var body: some View {
        VStack(alignment: .leading) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(verbatim: Money(cents: cents).dollars)
                .font(emphasized ? .headline : .body)
                .fontWeight(emphasized ? .semibold : .regular)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct SentHistorySection: View {
    let group: ActionGroup
    @State private var isExpanded = false

    var body: some View {
        Section {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.green)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Sent to YNAB")
                            .font(.headline)
                            .foregroundStyle(.green)
                        Text(summary)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Sent to YNAB, \(summary)")
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            .accessibilityHint(isExpanded ? "Collapses sent transactions" : "Shows sent transactions")

            if isExpanded {
                ForEach(group.rows) { row in
                    SentHistoryRow(row: row)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
        .listRowBackground(AppTheme.card.opacity(isExpanded ? 0.78 : 0.58))
        .listRowSeparatorTint(.white.opacity(0.12))
    }

    private var summary: String {
        let noun = group.rows.count == 1 ? "transaction" : "transactions"
        return "\(group.rows.count) \(noun) · \(Money(cents: group.subtotalCents).dollars)"
    }
}

private struct SentHistoryRow: View {
    let row: ActionRow

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(row.title)
                    .foregroundStyle(.white.opacity(0.86))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(1)
                Spacer()
                Text(verbatim: Money(cents: row.balanceEffectCents).dollars)
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.86))
            }
            Text(row.detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            HStack {
                Text(row.date.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Sent")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.green)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

private struct ActionGroupSection<Destination: View>: View {
    let group: ActionGroup
    let model: ReconcileViewModel
    @ViewBuilder let destination: (ActionRow) -> Destination

    var body: some View {
        Section {
            ForEach(group.rows) { row in
                ActionRowContainer(
                    row: row,
                    model: model,
                    destination: { destination(row) }
                )
            }
        } header: {
            ActionGroupHeader(
                title: group.title,
                count: group.rows.count,
                subtotalCents: group.subtotalCents
            )
        } footer: {
            Text(group.explanation)
        }
        .appCardRows()
    }
}

private struct ActionGroupHeader: View {
    let title: String
    let count: Int
    let subtotalCents: Int

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(title)
                Text("\(count)")
                    .foregroundStyle(.secondary)
                Spacer()
                Text(verbatim: Money(cents: subtotalCents).dollars)
            }
            VStack(alignment: .leading) {
                Text("\(title) · \(count)")
                Text(verbatim: Money(cents: subtotalCents).dollars)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct ActionRowContainer<Destination: View>: View {
    let row: ActionRow
    let model: ReconcileViewModel
    @ViewBuilder let destination: () -> Destination
    @State private var isChoosingPurchase = false
    @State private var isLinkingSaver = false

    /// A correction is read out with its reason and fix, since that is what the row is for.
    private var detailsLabel: String {
        guard let amend = row.amend else { return "View details for \(row.title)" }
        return "\(row.title), \(row.detail), \(amend.shortInstruction)"
    }

    var body: some View {
        let locked = model.isLocked(row)
        let isLinkedTransfer = if case .linked = row.transfer { true } else { false }
        let saverLinkRequired = if case .unlinkedSaver = row.transfer { true } else { false }
        let categoryRequired = row.isSendable && !isLinkedTransfer && model.draft(for: row).categoryID == nil
        // Corrections and queries can't be sent, but their detail screen explains what to do in YNAB.
        let readOnlyDetail = row.kind == .amend || row.kind == .query
        // A repayment with no purchase chosen opens the split picker directly.
        let purchaseRequired = row.kind == .share && !row.isSendable

        HStack(alignment: .top, spacing: 12) {
            if row.isSendable && !locked {
                SendSelectionButton(model: model, row: row)
                    .padding(.top, 2)
            }

            if row.isSendable || readOnlyDetail {
                CardNavigationLink(destination: destination) {
                    ActionRowLabel(
                        row: row,
                        status: categoryRequired ? .categoryRequired : .none
                    )
                }
                .accessibilityLabel(detailsLabel)
                .accessibilityHint("Opens transaction details")
            } else if purchaseRequired {
                Button {
                    isChoosingPurchase = true
                } label: {
                    ActionRowLabel(row: row, status: .purchaseRequired)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Choose the purchase for \(row.title)")
                .accessibilityHint("Opens the ranked purchases this repayment could belong to")
            } else if saverLinkRequired {
                Button {
                    isLinkingSaver = true
                } label: {
                    ActionRowLabel(row: row, status: .saverLinkRequired)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Link the Saver for \(row.title)")
                .accessibilityHint("Opens Saver links")
            } else {
                ActionRowLabel(row: row, status: .none)
            }

            if row.isSendable && !locked {
                HStack(spacing: 0) {
                    Divider()

                    if categoryRequired {
                        CategorySelectionLink(model: model, row: row)
                    } else {
                        DetailsChevronLink(
                            title: row.title,
                            destination: destination
                        )
                    }
                }
            } else if readOnlyDetail {
                HStack(spacing: 0) {
                    Divider()
                    DetailsChevronLink(
                        title: row.title,
                        destination: destination
                    )
                }
            } else if purchaseRequired {
                HStack(spacing: 0) {
                    Divider()
                    RequiredActionChevron(
                        label: "Choose the purchase for \(row.title)",
                        hint: "Opens the ranked purchases this repayment could belong to"
                    ) {
                        isChoosingPurchase = true
                    }
                }
            } else if saverLinkRequired {
                HStack(spacing: 0) {
                    Divider()
                    RequiredActionChevron(
                        label: "Link the Saver for \(row.title)",
                        hint: "Opens Saver links"
                    ) {
                        isLinkingSaver = true
                    }
                }
            }
        }
        .navigationDestination(isPresented: $isLinkingSaver) {
            SaverLinksView(model: model)
        }
        .sheet(isPresented: $isChoosingPurchase) {
            SplitPickerView(model: model, depositID: row.id)
        }
    }
}

/// The orange chevron on a row that needs a purchase or a Saver link; laid out like
/// `CategorySelectionLink`.
private struct RequiredActionChevron: View {
    let label: String
    let hint: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.right")
                .font(.body.weight(.semibold))
                .foregroundStyle(.orange)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(minWidth: 52, maxWidth: 52, minHeight: 44, maxHeight: .infinity)
        .contentShape(Rectangle())
        .clipped()
        .accessibilityLabel(label)
        .accessibilityHint(hint)
    }
}

private struct CardNavigationLink<Destination: View, Label: View>: View {
    @ViewBuilder let destination: () -> Destination
    @ViewBuilder let label: () -> Label
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            label()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .navigationDestination(isPresented: $isPresented) {
            destination()
        }
    }
}

private struct DetailsChevronLink<Destination: View>: View {
    let title: String
    @ViewBuilder let destination: () -> Destination
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            Image(systemName: "chevron.right")
                .font(.body.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(minWidth: 52, maxWidth: 52, minHeight: 44, maxHeight: .infinity)
        .contentShape(Rectangle())
        .clipped()
        .accessibilityLabel("View details for \(title)")
        .accessibilityHint("Opens transaction details")
        .navigationDestination(isPresented: $isPresented) {
            destination()
        }
    }
}

private struct CategorySelectionLink: View {
    let model: ReconcileViewModel
    let row: ActionRow
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            Image(systemName: "chevron.right")
                .font(.body.weight(.semibold))
                .foregroundStyle(.orange)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(minWidth: 52, maxWidth: 52, minHeight: 44, maxHeight: .infinity)
        .contentShape(Rectangle())
        .clipped()
        .accessibilityLabel("Choose a category for \(row.title)")
        .accessibilityHint("Opens the YNAB category list")
        .navigationDestination(isPresented: $isPresented) {
            CategoryPickerView(model: model, row: row)
        }
    }
}

private struct SendSelectionButton: View {
    let model: ReconcileViewModel
    let row: ActionRow

    var body: some View {
        let blocked = !model.isReadyToSend(row)
        let logUnavailable = model.pushedLogNeedsReset
        let selected = model.selectedRowIDs.contains(row.id)
        Button {
            model.toggleSelection(for: row)
        } label: {
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .imageScale(.large)
        }
        .buttonStyle(.plain)
        .disabled(blocked || logUnavailable)
        .accessibilityLabel(
            logUnavailable ? "Cannot select; pushed log must be reset" :
                blocked ? "Cannot select; category required" :
                selected ? "Remove from send selection" : "Include in send selection"
        )
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ActionRowLabel: View {
    enum Status {
        case none
        case categoryRequired
        case purchaseRequired
        case saverLinkRequired
        case sent
    }

    let row: ActionRow
    let status: Status
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // At accessibility sizes the name wraps above the amount; side by side it is cut to "…".
        let isLargeText = dynamicTypeSize.isAccessibilitySize
        let titleLayout = isLargeText
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        let statusLayout = isLargeText
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .lastTextBaseline))

        VStack(alignment: .leading, spacing: 4) {
            titleLayout {
                Text(row.title)
                    .font(.body)
                    // Two lines, so "Transfer to Holiday" keeps the name that matters.
                    .lineLimit(isLargeText ? nil : 2)
                    .truncationMode(.tail)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                if !isLargeText {
                    Spacer()
                }
                Text(verbatim: Money(cents: row.balanceEffectCents).dollars)
                    .font(.body.monospacedDigit())
                    // At accessibility sizes a long amount shrinks rather than widening the row.
                    .lineLimit(1)
                    .minimumScaleFactor(isLargeText ? 0.5 : 1)
                    .fixedSize(horizontal: !isLargeText, vertical: false)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if row.transfer != nil {
                    Image(systemName: "arrow.left.arrow.right")
                        .imageScale(.small)
                        .accessibilityHidden(true)
                }
                Text(row.detail)
                    .lineLimit(isLargeText ? nil : 1)
                    .truncationMode(.tail)
                    .multilineTextAlignment(.leading)
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            if let amend = row.amend {
                Text(amend.shortInstruction)
                    .font(.subheadline)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            statusLayout {
                Text(row.date.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(isLargeText ? 0.5 : 1)
                if !isLargeText {
                    Spacer()
                }
                switch status {
                case .none:
                    EmptyView()
                case .categoryRequired:
                    Text("Category required")
                        .font(.caption)
                        .fontWeight(.medium)
                        .foregroundStyle(.orange)
                case .purchaseRequired:
                    Text("Purchase required")
                        .font(.caption)
                        .fontWeight(.medium)
                        .foregroundStyle(.orange)
                case .saverLinkRequired:
                    Text("Link Saver")
                        .font(.caption)
                        .fontWeight(.medium)
                        .foregroundStyle(.orange)
                case .sent:
                    Label("Sent", systemImage: "lock.fill")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(.green)
                        .accessibilityLabel("Transaction sent")
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            [row.title, row.detail, row.amend?.shortInstruction, row.date.description]
                .compactMap { $0 }
                .joined(separator: ", ")
        )
        .accessibilityValue(Money(cents: row.balanceEffectCents).dollars)
    }
}

#if DEBUG
#Preview("Reconcile · Light") {
    ReconcileView(model: .fixturePreview())
        .preferredColorScheme(.light)
}

#Preview("Reconcile · Dark") {
    ReconcileView(model: .fixturePreview())
        .preferredColorScheme(.dark)
}

#Preview("Reconcile · Repaid bill the app sent") {
    ReconcileView(model: .repaidBillPreview())
}

#Preview("Reconcile · Shared account question") {
    ReconcileView(model: .sharedAccountLaunch())
}

#Preview("Reconcile · Savers") {
    ReconcileView(model: .sharedAccountLaunch(linked: true))
}

#Preview("Reconcile · Savers · AX5") {
    ReconcileView(model: .sharedAccountLaunch(linked: true))
        .environment(\.dynamicTypeSize, .accessibility5)
}

#Preview("Reconcile · AX5") {
    ReconcileView(model: .fixturePreview())
        .environment(\.dynamicTypeSize, .accessibility5)
}
#endif
