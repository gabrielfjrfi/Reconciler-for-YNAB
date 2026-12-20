import SwiftUI

/// The pages of the welcome tour, in order.
enum WelcomeTourPage: Int, CaseIterable, Identifiable {
    case welcome, findsGaps, addsForYou, whatYouNeed
    var id: Int { rawValue }
    var isLast: Bool { self == Self.allCases.last }
    var next: WelcomeTourPage? { WelcomeTourPage(rawValue: rawValue + 1) }
}

/// Setup's Welcome step (plan 018): a four-page tour of who the app is for, what it does
/// and what is needed, ending in "Set up" or "Try with sample data".
struct WelcomeTour: View {
    let onSetUp: () -> Void
    let onTrySampleData: () -> Void
    @State private var page: WelcomeTourPage = .welcome

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                ForEach(WelcomeTourPage.allCases) { page in
                    WelcomeTourPageView(page: page)
                        .tag(page)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            buttons
                // Fixed below the pages: cap its text so at the largest sizes the buttons
                // don't crowd out the page they belong to. The pages themselves scroll.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 8)
        }
    }

    @ViewBuilder
    private var buttons: some View {
        VStack(spacing: 10) {
            if page.isLast {
                SetupPrimaryButton("Set up", action: onSetUp)
                Button("Try with sample data", action: onTrySampleData)
                    .frame(maxWidth: .infinity)
                Text("No accounts? See how it works with made-up transactions.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                SetupPrimaryButton("Next") {
                    if let next = page.next {
                        withAnimation { page = next }
                    }
                }
                Button("Skip") {
                    withAnimation { page = .whatYouNeed }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

// MARK: - Pages

private struct WelcomeTourPageView: View {
    let page: WelcomeTourPage

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if page != .whatYouNeed {
                    IllustrationCard { illustration }
                        // A picture with one VoiceOver label: cap its text so it can't fill the
                        // page at accessibility sizes. The page's own text still scales fully.
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                }

                Text(title)
                    .font(.title2)
                    .fontWeight(.semibold)

                content
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            // Room above the page dots.
            .padding(.bottom, 48)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var title: String {
        switch page {
        case .welcome: "Welcome to Reconciler"
        case .findsGaps: "Finds the gaps"
        case .addsForYou: "Adds them for you"
        case .whatYouNeed: "What you'll need"
        }
    }

    @ViewBuilder
    private var illustration: some View {
        switch page {
        case .welcome:
            UpAndYNABIllustration()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Up and YNAB, compared")
        case .findsGaps:
            FindsGapsIllustration()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Examples: a purchase missing from YNAB, an amount that differs, and a repayment paired with a dinner")
        case .addsForYou:
            AddsForYouIllustration()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Example: a purchase with a category, ready to add to YNAB")
        case .whatYouNeed:
            EmptyView()
        }
    }

    @ViewBuilder
    private var content: some View {
        switch page {
        case .welcome:
            Text("For Up Bank customers who keep their YNAB plan up to date by hand.")
            Text("**Compares.** It reads your Up transactions and the YNAB account you enter them into.")
        case .findsGaps:
            Text("It shows what's missing from YNAB and which amounts differ, and it matches a partner's repayment to the purchase it covers.")
        case .addsForYou:
            Text("You pick the categories and payees, and Reconciler adds the approved transactions to YNAB. It never edits or deletes anything that's already there.")
        case .whatYouNeed:
            WhatYouNeedList()
        }
    }
}

/// The rounded card behind a page's illustration, about 180 pt tall at the default text size.
private struct IllustrationCard<Content: View>: View {
    @ViewBuilder let content: Content

    @ScaledMetric(relativeTo: .body) private var height = 180

    var body: some View {
        content
            .frame(maxWidth: .infinity, minHeight: height)
            .padding(16)
            .background(AppTheme.card.opacity(0.96), in: RoundedRectangle(cornerRadius: 20))
    }
}

private struct WhatYouNeedList: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            NeedItem(number: 1, systemImage: "key.fill") {
                Text("An Up account and a free Up personal access token.")
                    .fontWeight(.semibold)
                Text("Up gives you one in about a minute at api.up.com.au, and you paste it in on the next step.")
                Link("How to get your Up token", destination: URL(string: "https://api.up.com.au/getting_started")!)
            }
            NeedItem(number: 2, systemImage: "person.crop.circle.badge.checkmark") {
                Text("A YNAB account.")
                    .fontWeight(.semibold)
                Text("You sign in with YNAB, so Reconciler never sees your YNAB password.")
            }
            Text("Reconciler is an independent app. It isn't made by Up or YNAB. Your Up token is kept only in this iPhone's Keychain.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

private struct NeedItem<Content: View>: View {
    let number: Int
    let systemImage: String
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: systemImage)
                .foregroundStyle(AppTheme.accent)
                .frame(minWidth: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(verbatim: "\(number).")
                        .fontWeight(.semibold)
                    VStack(alignment: .leading, spacing: 6) {
                        content
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(AppTheme.card.opacity(0.96), in: RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - Illustrations (pictures only: made-up data, nothing tappable)

private struct UpAndYNABIllustration: View {
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { tiles }
            VStack(spacing: 12) { tiles }
        }
    }

    @ViewBuilder
    private var tiles: some View {
        IllustrationTile(systemImage: "building.columns", label: "Up")
        Image(systemName: "arrow.left.arrow.right")
            .font(.title)
            .fontWeight(.semibold)
            .foregroundStyle(AppTheme.accent)
        IllustrationTile(systemImage: "list.bullet.rectangle", label: "YNAB")
    }
}

private struct IllustrationTile: View {
    let systemImage: String
    let label: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.largeTitle)
            Text(label)
                .font(.headline)
        }
        .foregroundStyle(.primary)
        .frame(minWidth: 96, minHeight: 96)
        .padding(12)
        .background(AppTheme.featureCard, in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct FindsGapsIllustration: View {
    var body: some View {
        VStack(spacing: 10) {
            ExampleRow(payee: "Corner Café", amount: "−$5.50") {
                ExampleTag(text: "Missing from YNAB", color: AppTheme.standout)
            }
            ExampleRow(payee: "Grocer", amount: "−$84.20") {
                ExampleTag(text: "Amount differs", color: AppTheme.accent)
            }
            ExampleRow(payee: "Repayment from partner", amount: "+$30.00") {
                ExampleTag(text: "Paired with Dinner", color: .green)
            }
        }
    }
}

private struct AddsForYouIllustration: View {
    var body: some View {
        VStack(spacing: 16) {
            ExampleRow(payee: "Corner Café", amount: "−$5.50") {
                HStack(spacing: 6) {
                    ExampleTag(text: "Eating out", color: AppTheme.accent)
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }
            Text("Add to YNAB")
                .font(.headline)
                .foregroundStyle(.white)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .background(AppTheme.standout, in: Capsule())
        }
    }
}

/// A static row styled like the reconcile list: payee left, amount right, a tag below the payee.
private struct ExampleRow<Tag: View>: View {
    let payee: String
    let amount: String
    @ViewBuilder let tag: Tag

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(payee)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                tag
            }
            Spacer(minLength: 8)
            Text(amount)
                .font(.subheadline)
                .monospacedDigit()
        }
        .padding(10)
        .background(AppTheme.featureCard, in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct ExampleTag: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption)
            .fontWeight(.semibold)
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.18), in: Capsule())
    }
}

#if DEBUG
#Preview("Welcome tour") {
    WelcomeTour(onSetUp: {}, onTrySampleData: {})
        .appListSurface()
}
#endif
