import Networking
import SwiftUI
import TransactionKit

struct ReconcileView: View {
    @Bindable var model: ReconcileViewModel
    /// Leaves sample mode; only used when `model.isSampleMode`.
    var exitSampleMode: () -> Void = {}
    @State private var celebrationID: UUID?
    @State private var listHeight: CGFloat = 0
    private static let balancesID = "balances"
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Before the first refresh there is nothing to review and no title to give.
    private var isOpening: Bool {
        model.reconciliation == nil
    }

    private var hasOpeningMessage: Bool {
        model.showsYNABSignInPrompt || model.statusMessage != nil
    }

    /// With a message or very large text, the note follows the content instead of covering it.
    private var dateNoteScrolls: Bool {
        hasOpeningMessage || dynamicTypeSize.isAccessibilitySize
    }

    private var openingDateNote: some View {
        Text(model.openingDateLine)
            .font(.subheadline)
            .foregroundStyle(.white.opacity(0.75))
    }

    var body: some View {
        ScrollViewReader { proxy in
            content
                .onChange(of: model.completedSendCount) {
                    // The balances are what the person sees first after a send.
                    withAnimation { proxy.scrollTo(Self.balancesID, anchor: .top) }
                    if model.hasNoDiscrepancies { celebrationID = UUID() }
                }
        }
    }

    private var content: some View {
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
                            accountBalances: model.accountBalances,
                            isJointUpAccount: model.isJointUpAccount
                        )
                        .id(Self.balancesID)
                    }
                    .listRowBackground(AppTheme.featureCard.opacity(0.98))
                    let savers = SaverSummary(model.saverBalances)
                    if !savers.isEmpty {
                        Section {
                            SaverBalanceRows(summary: savers, model: model)
                        } header: {
                            if !savers.attention.isEmpty {
                                Text("Savers")
                                    .accessibilityAddTraits(.isHeader)
                            }
                        }
                        .listRowBackground(AppTheme.featureCard.opacity(0.98))
                    }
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
                    if model.asksAboutSaverInterest {
                        Section {
                            SaverInterestCard { turnOn in
                                Task { await model.answerSaverInterestQuestion(turnOn: turnOn) }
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
                    if model.hasNoDiscrepancies {
                        Text(model.isJointUpAccount ? "No gap between 2Up and YNAB." : "No gap between UP and YNAB.")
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
                    ForEach(groups.filter { $0.id == .sent }) { group in
                        SentHistorySection(group: group)
                    }
                    } else {
                        Section {
                            // The sign-in prompt below is the one instruction while it shows.
                            OpeningView(
                                hint: model.showsYNABSignInPrompt ? nil : model.openingHint,
                                showsArrow: !model.needsSetup
                            )
                            // Near the middle of the screen, or higher when a message follows it.
                            .frame(minHeight: listHeight * (hasOpeningMessage ? 0.35 : 0.7))
                            .listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        }
                        StatusSection(model: model)
                        if dateNoteScrolls {
                            Section {
                                openingDateNote
                                    .frame(maxWidth: .infinity)
                                    .listRowBackground(Color.clear)
                                    .listRowSeparator(.hidden)
                            }
                        }
                    }
                }
                if let caption = model.startDateCaption {
                    Section {
                        StartDateCaption(text: caption)
                    }
                }
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { height in
                listHeight = height
            }
            .safeAreaInset(edge: .bottom) {
                if isOpening, !dateNoteScrolls {
                    openingDateNote
                        .padding(.bottom, 12)
                }
            }
            .appListSurface()
            .toolbarBackground(.hidden, for: .tabBar)
            .navigationTitle(isOpening ? "" : model.resultTitle)
            .toolbar {
                if !isOpening {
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
            }
            .appPullToRefresh(
                isRefreshing: model.isRefreshing,
                lastRefreshDate: model.lastRefreshDate,
                // The opening screen has no title bar to draw the indicator in.
                indicatorOffset: isOpening ? 0 : -55,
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
            .sheet(item: $model.review, onDismiss: model.dismissSendResult) { review in
                ReviewSheet(model: model, review: review)
            }
        }
    }
}

/// Refresh failures and the YNAB sign-in prompt. Shown both with results on screen and
/// on the opening screen, so a failed refresh is never silent.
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
        QuestionCard(
            title: title,
            systemImage: "person.2.fill",
            text: text,
            applyTitle: buttonTitles.apply,
            keepTitle: buttonTitles.keep,
            answer: answer
        )
    }
}

/// Asks once whether to read the Savers' YNAB accounts, which the app didn't read before.
private struct SaverInterestCard: View {
    let answer: (Bool) -> Void

    var body: some View {
        QuestionCard(
            title: "Enter Saver interest?",
            systemImage: "percent",
            text: "Up pays interest into your Savers. To enter it without duplicates, the app needs to read the entries of the YNAB accounts linked to them. It didn't read those before.",
            applyTitle: "Turn on",
            keepTitle: "Not now",
            answer: answer
        )
    }
}

/// A question about a setting, with its two answers.
private struct QuestionCard: View {
    let title: String
    let systemImage: String
    let text: String
    let applyTitle: String
    let keepTitle: String
    /// True applies the change, false keeps the setting as it is.
    let answer: (Bool) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let buttonLayout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 12))
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            buttonLayout {
                Button(applyTitle) { answer(true) }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.standout)
                    .foregroundStyle(.white)
                Button(keepTitle) { answer(false) }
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

/// The Savers, in a section under the balances: one line while they all match, and a line of
/// its own for each one that doesn't. Information only: nothing here is sent.
private struct SaverBalanceRows: View {
    let summary: SaverSummary
    let model: ReconcileViewModel
    @State private var isExpanded = false

    var body: some View {
        ForEach(summary.attention) { balance in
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
        if let text = summary.matchingText {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark")
                        .imageScale(.small)
                        .fontWeight(.semibold)
                        .foregroundStyle(.green)
                    Text(text)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .font(.subheadline)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            .accessibilityHint(isExpanded ? "Hides their balances" : "Shows their balances")
            .accessibilityAddTraits(.isButton)

            if isExpanded {
                ForEach(summary.matching) { balance in
                    SaverBalanceRow(balance: balance)
                }
            }
        }
    }
}

private struct SaverBalanceRow: View {
    let balance: SaverBalance
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var status: (text: String, icon: String?, color: Color) {
        switch balance.status {
        case .matches:
            ("Matches", "checkmark", .green)
        case .matchesAfterRefresh:
            ("Matches after the next refresh", "arrow.left.arrow.right", AppTheme.accent)
        case let .differs(cents):
            ("Differs by \(Money(cents: cents).dollarsInText)", nil, .orange)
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
    let indicatorOffset: CGFloat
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
                    .offset(y: indicatorOffset)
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
        indicatorOffset: CGFloat,
        refresh: @escaping () async -> Void
    ) -> some View {
        modifier(
            PullToRefreshModifier(
                isRefreshing: isRefreshing,
                lastRefreshDate: lastRefreshDate,
                indicatorOffset: indicatorOffset,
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
    let isJointUpAccount: Bool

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
                BalanceValueView(title: isJointUpAccount ? "2Up" : "Up", cents: upCents)
                Spacer()
                BalanceValueView(title: "YNAB", cents: ynabCents)
                Spacer()
                BalanceValueView(title: "Difference", cents: differenceCents, emphasized: true)
            }
            VStack(alignment: .leading) {
                BalanceValueView(title: isJointUpAccount ? "2Up" : "Up", cents: upCents)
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
                Text(verbatim: Money(cents: row.balanceEffectCents).signedDollars)
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.86))
            }
            Text(row.detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            HStack {
                Text(row.date.entryText())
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
                if row.payments.isEmpty {
                    ActionRowContainer(
                        row: row,
                        model: model,
                        destination: { destination(row) }
                    )
                } else {
                    InterestRowContainer(row: row, model: model)
                }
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
    /// Where a tap on the entry goes: to whatever it still needs, else to its details.
    private enum Target {
        case details
        case category
        case purchase
        case saverLink
    }

    let row: ActionRow
    let model: ReconcileViewModel
    @ViewBuilder let destination: () -> Destination
    @State private var isShowingDetails = false
    @State private var isChoosingCategory = false
    @State private var isChoosingPurchase = false
    @State private var isLinkingSaver = false

    private var target: Target {
        if case .unlinkedSaver = row.transfer { return .saverLink }
        if row.isSendable {
            // A linked transfer has no category to choose.
            return row.transfer == nil && model.draft(for: row).categoryID == nil ? .category : .details
        }
        // A repayment with no purchase chosen can't be sent. Corrections and queries can't
        // either, but their details explain what to do in YNAB.
        return row.kind == .share ? .purchase : .details
    }

    var body: some View {
        let suggestion = model.suggestedCategory(for: row)
        HStack(alignment: .center, spacing: 12) {
            if row.isSendable {
                SendSelectionButton(model: model, row: row, suggestion: suggestion)
            } else if row.kind == .add || row.kind == .share {
                // No button yet, but the name stays in line with the rows that have one.
                // A hidden circle, so the space grows with the text size as the button does.
                Image(systemName: "circle")
                    .imageScale(.large)
                    .frame(minWidth: 32, minHeight: 44)
                    .hidden()
            }
            Button(action: open) {
                ActionRowLabel(row: row, line: line(suggestion: suggestion))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(hint)
        }
        .navigationDestination(isPresented: $isShowingDetails) {
            destination()
        }
        .navigationDestination(isPresented: $isLinkingSaver) {
            SaverLinksView(model: model)
        }
        .sheet(isPresented: $isChoosingCategory) {
            CategoryPickerView(model: model, row: row)
        }
        .sheet(isPresented: $isChoosingPurchase) {
            SplitPickerView(model: model, depositID: row.id)
        }
    }

    private func open() {
        switch target {
        case .details: isShowingDetails = true
        case .category: isChoosingCategory = true
        case .purchase: isChoosingPurchase = true
        case .saverLink: isLinkingSaver = true
        }
    }

    private var hint: LocalizedStringKey {
        switch target {
        case .details: "Opens transaction details"
        case .category: "Opens the YNAB category list"
        case .purchase: "Opens the ranked purchases this repayment could belong to"
        case .saverLink: "Opens Saver links"
        }
    }

    private func line(suggestion: YNABCategory?) -> EntryLine {
        switch target {
        case .purchase, .saverLink:
            return .needed(row.detail)
        case .category:
            if let suggestion { return .suggested(suggestion.name) }
            return .needed("Choose a category")
        case .details:
            if row.kind == .query { return .settled(row.ynabEntry?.category ?? "No category") }
            return .settled(model.draft(for: row).categoryName ?? row.detail)
        }
    }
}

/// All the Saver interest still to enter: one button for all of it, and a tap shows each payment.
private struct InterestRowContainer: View {
    let row: ActionRow
    let model: ReconcileViewModel
    @State private var isShowingPayments = false

    var body: some View {
        let line = model.interestLine(for: row.payments)
        HStack(alignment: .center, spacing: 12) {
            SelectionCircleButton(
                isSelected: model.isInterestSelected,
                isSuggestion: line.isSuggestion,
                isDisabled: !model.canSelectInterest || model.pushedLogNeedsReset,
                label: selectionLabel(line)
            ) {
                model.toggleSelection(for: row)
            }
            Button {
                isShowingPayments = true
            } label: {
                ActionRowLabel(row: row, line: line)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows each Saver's interest and its category")
        }
        .navigationDestination(isPresented: $isShowingPayments) {
            SaverInterestView(model: model)
        }
    }

    private func selectionLabel(_ line: EntryLine) -> String {
        if model.pushedLogNeedsReset { return "Cannot select; pushed log must be reset" }
        return switch line {
        case .needed: "Cannot select \(row.title); choose a category first"
        case let .suggested(text): "Confirm \(text) for \(row.title)"
        case .settled:
            model.isInterestSelected
                ? "Remove \(row.title) from send selection"
                : "Include \(row.title) in send selection"
        }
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

private struct SendSelectionButton: View {
    let model: ReconcileViewModel
    let row: ActionRow
    let suggestion: YNABCategory?

    var body: some View {
        let blocked = !model.isReadyToSend(row) && suggestion == nil
        let logUnavailable = model.pushedLogNeedsReset
        let selected = model.selectedRowIDs.contains(row.id)
        SelectionCircleButton(
            isSelected: selected,
            isSuggestion: suggestion != nil,
            isDisabled: blocked || logUnavailable,
            label: label(blocked: blocked, logUnavailable: logUnavailable, selected: selected)
        ) {
            model.toggleSelection(for: row)
        }
    }

    private func label(blocked: Bool, logUnavailable: Bool, selected: Bool) -> String {
        if logUnavailable { return "Cannot select; pushed log must be reset" }
        if let suggestion { return "Confirm \(suggestion.name) for \(row.title)" }
        if blocked { return "Cannot select \(row.title); choose a category first" }
        return selected ? "Remove \(row.title) from send selection" : "Include \(row.title) in send selection"
    }
}

/// The round button that ticks a row, orange while it would confirm a suggestion.
private struct SelectionCircleButton: View {
    let isSelected: Bool
    let isSuggestion: Bool
    let isDisabled: Bool
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .imageScale(.large)
                .foregroundStyle(isSuggestion ? AnyShapeStyle(AppTheme.standout) : AnyShapeStyle(.primary))
                .frame(minWidth: 32, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Under a purchase that was covered from a Saver, in the list and in the review.
struct CoveredFromLabel: View {
    let saverName: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: "arrow.left.arrow.right")
                .imageScale(.small)
                .accessibilityHidden(true)
            Text("Covered from \(saverName)")
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }
}

/// A category the app suggests, in the list and at the top of the category picker.
struct SuggestedCategoryLabel: View {
    let name: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: "sparkle")
                .imageScale(.small)
                .accessibilityHidden(true)
            Text(name)
        }
        .foregroundStyle(AppTheme.suggestion)
    }
}

/// The line under an entry's name.
enum EntryLine: Equatable {
    /// A category, or what the row is.
    case settled(String)
    /// The category the app suggests, until the person confirms it.
    case suggested(String)
    /// What the entry still needs from the person.
    case needed(String)

    var isSuggestion: Bool {
        if case .suggested = self { true } else { false }
    }
}

/// An entry: its name and category on the left, its amount and date on the right.
struct ActionRowLabel: View {
    let row: ActionRow
    let line: EntryLine
    /// Shown instead of the row's own title.
    var title: String?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Entries to make are signed. For the other groups the amount is a correction, where a
    /// plus sign would look like money in.
    private var amount: String {
        let money = Money(cents: row.balanceEffectCents)
        return row.kind == .add || row.kind == .share ? money.signedDollars : money.dollars
    }

    var body: some View {
        // At accessibility sizes the amount goes under the name; side by side neither fits.
        let isLargeText = dynamicTypeSize.isAccessibilitySize
        let layout = isLargeText
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))

        layout {
            VStack(alignment: .leading, spacing: 4) {
                Text(title ?? row.title)
                    // Two lines, so "Transfer to Holiday" keeps the name that matters.
                    .lineLimit(isLargeText ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
                secondLine
                    .font(.subheadline)
                    .lineLimit(isLargeText ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
                if let cover = row.cover {
                    CoveredFromLabel(saverName: cover.saverName)
                }
                if let savers = row.saverCountText {
                    Text(savers)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if let amend = row.amend {
                    Text(amend.shortInstruction)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.leading)
            if !isLargeText {
                Spacer(minLength: 0)
            }
            VStack(alignment: isLargeText ? .leading : .trailing, spacing: 4) {
                Text(verbatim: amount)
                    .font(.body.monospacedDigit())
                    .lineLimit(1)
                    // At accessibility sizes a long amount shrinks rather than widening the row.
                    .minimumScaleFactor(isLargeText ? 0.5 : 1)
                Text(row.date.entryText())
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(isLargeText ? 0.5 : 1)
            }
            .fixedSize(horizontal: !isLargeText, vertical: false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            [title ?? row.title, spokenLine, row.cover.map { "Covered from \($0.saverName)" }, row.saverCountText, row.amend?.shortInstruction, row.date.entryText()]
                .compactMap { $0 }
                .joined(separator: ", ")
        )
        .accessibilityValue(amount)
    }

    @ViewBuilder
    private var secondLine: some View {
        switch line {
        case let .settled(text):
            Text(text)
                .foregroundStyle(.secondary)
        case let .suggested(text):
            SuggestedCategoryLabel(name: text)
        case let .needed(text):
            Text(text)
                .foregroundStyle(AppTheme.standout)
        }
    }

    private var spokenLine: String {
        switch line {
        case let .settled(text), let .needed(text): text
        case let .suggested(text): "Suggested category: \(text)"
        }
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

#Preview("Reconcile · Covered purchase") {
    ReconcileView(model: .sharedAccountLaunch(linked: true, coveredPurchase: true))
}

#Preview("Reconcile · Saver interest") {
    ReconcileView(model: .sharedAccountLaunch(linked: true, saverInterest: .rows))
}

#Preview("Reconcile · Saver interest question") {
    ReconcileView(model: .sharedAccountLaunch(linked: true, saverInterest: .question))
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
