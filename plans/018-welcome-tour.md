# 018 — Welcome tour for new users

## Goal
A new user's first screen becomes a short four-page tour instead of one
sentence. It says who the app is for, shows what it does with small
illustrations, and lists what they need (an Up account with a free Up
personal access token, and a YNAB account) before "Set up" or "Try with
sample data". It also gives App Review the context it has been missing.

## Milestone
M1 1.0 on the App Store (`ROADMAP.md`). Changes setup's Welcome step only.

## Why
Gabriel asked for a welcome that explains the app is for Up Bank customers
who keep YNAB by hand, what is needed to use it and what it does, as a
little tour rather than plain text (project chat, 2026-12-20). Apple's
reviews so far misread the Up token as a paid API key (3.1.1); the tour says
plainly that the token is free and comes from Up. The wording below was
approved by Gabriel; use it exactly.

## Scope
App target only: `YNAB Reconciler/SetupView.swift` and one new file. Not
`TransactionKit/`, not `ReconcileViewModel.swift`, not `ContentView.swift`.

### 1. `YNAB Reconciler/WelcomeTour.swift` (new)
Replaces the private `WelcomeStep` in `SetupView.swift` (delete it there).

```swift
/// The pages of the welcome tour, in order.
enum WelcomeTourPage: Int, CaseIterable, Identifiable {
    case welcome, findsGaps, addsForYou, whatYouNeed
    var id: Int { rawValue }
    var isLast: Bool { self == Self.allCases.last }
    var next: WelcomeTourPage? { WelcomeTourPage(rawValue: rawValue + 1) }
}

struct WelcomeTour: View {
    let onSetUp: () -> Void
    let onTrySampleData: () -> Void
    @State private var page: WelcomeTourPage = .welcome
    ...
}
```

Layout:
- A `TabView(selection: $page)` with `.tabViewStyle(.page(indexDisplayMode: .always))`
  and `.indexViewStyle(.page(backgroundDisplayMode: .always))`, on the
  existing gradient (`appListSurface()` already applied by `SetupView`).
- Each page is a `ScrollView` (so the largest text sizes scroll) holding, top
  to bottom: an illustration (about 180 pt tall at default text size, in a
  rounded card using `AppTheme.card`), a title (`.title2`, semibold), then the
  page's text.
- Below the `TabView`, fixed at the bottom: on pages 1-3 a `SetupPrimaryButton`
  "Next" (moves to `page.next` with animation) and a plain "Skip" button that
  jumps to `.whatYouNeed`. On the last page, `SetupPrimaryButton` "Set up"
  (calls `onSetUp`) and a plain "Try with sample data" button with the caption
  below it.
- Make `SetupPrimaryButton` internal (drop its `private`) so this
  file can use it. No change to its look.
- The tour always opens on page 1, including from Settings > Run setup again
  and after leaving sample mode.

Pages and exact wording:

**Page 1 — `.welcome`**
- Illustration: two tiles side by side, each an SF Symbol over a short
  label: `building.columns` "Up" and `list.bullet.rectangle` "YNAB", joined by
  `arrow.left.arrow.right` in `AppTheme.accent`. Symbols and text only; no
  Up or YNAB logos.
- Title: "Welcome to Reconciler"
- Text: "For Up Bank customers who keep their YNAB plan up to date by hand."
- Below it: "**Compares.** It reads your Up transactions and the YNAB account
  you enter them into."

**Page 2 — `.findsGaps`**
- Illustration: three small static rows, made-up data, styled like the
  reconcile list (payee left, amount right, a coloured tag below the payee):
  - "Corner Café" "−$5.50", tag "Missing from YNAB" in `AppTheme.standout`
  - "Grocer" "−$84.20", tag "Amount differs" in `AppTheme.accent`
  - "Repayment from partner" "+$30.00", tag "Paired with Dinner" in green
- Title: "Finds the gaps"
- Text: "It shows what's missing from YNAB and which amounts differ, and it
  matches a partner's repayment to the purchase it covers."

**Page 3 — `.addsForYou`**
- Illustration: one static row ("Corner Café" "−$5.50") with a category chip
  "Eating out" and a `checkmark.circle.fill` in green, above a capsule shaped
  like a button reading "Add to YNAB" in `AppTheme.standout`. It is a picture:
  not tappable.
- Title: "Adds them for you"
- Text: "You pick the categories and payees, and Reconciler adds the approved
  transactions to YNAB. It never edits or deletes anything that's already
  there."

**Page 4 — `.whatYouNeed`**
- No illustration; instead the two numbered items, each with an SF Symbol
  (`key.fill`, `person.crop.circle.badge.checkmark`):
  1. Bold "An Up account and a free Up personal access token." then "Up gives
     you one in about a minute at api.up.com.au, and you paste it in on the
     next step." then a `Link` "How to get your Up token" to
     `https://api.up.com.au/getting_started` (the URL `UpTokenStep` already uses).
  2. Bold "A YNAB account." then "You sign in with YNAB, so Reconciler never
     sees your YNAB password."
- Title: "What you'll need"
- Footnote (`.footnote`, secondary): "Reconciler is an independent app. It
  isn't made by Up or YNAB. Your Up token is kept only in this iPhone's
  Keychain."
- Buttons as above. Caption under "Try with sample data" (`.footnote`,
  secondary, centred): "No accounts? See how it works with made-up
  transactions."

Accessibility:
- Each illustration is one element: `.accessibilityElement(children: .ignore)`
  with a label: page 1 "Up and YNAB, compared", page 2 "Examples: a purchase
  missing from YNAB, an amount that differs, and a repayment paired with a
  dinner", page 3 "Example: a purchase with a category, ready to add to YNAB".
- Decorative symbols on page 4 are `.accessibilityHidden(true)`.

Strings stay inline in code, as elsewhere in the app (there is no String
Catalog yet; it is on the roadmap). Skip the String Catalog check and say so.

### 2. `YNAB Reconciler/SetupView.swift`
- `case .welcome:` shows `WelcomeTour(onSetUp: ..., onTrySampleData: onTrySampleData)`
  with the same `onSetUp` closure as today (`model.completeSetupWelcome()`
  then `step = .up`).
- On the welcome step, hide the navigation title (`.navigationTitle("")` only
  for `.welcome`; other steps keep "Set up"). Close stays where it is today.
- Delete the old `WelcomeStep`.

## Must not change
- `SetupStep`, `ReconcileViewModel` and its defaults keys: setup's resume
  logic and `completeSetupWelcome()` behave as now.
- Every setup step after Welcome, `ContentView.swift`, sample mode, Settings.
- `TransactionKit/`, `Fixtures/`, `SampleData/`, versions, product docs.
- Existing tests' bodies and expectations.

## Acceptance criteria
With `-FakeSetupData -ResetFakeSetup` on the iPhone 18 Pro simulator:
1. Launch shows page 1 with its illustration, title, text, page dots, Next
   and Skip.
2. Next shows page 2, then page 3, each with its illustration and text.
3. Swiping left and right also moves between pages, and the dots follow.
4. Skip on page 1 jumps to page 4: the two items, the link, the footnote,
   "Set up", "Try with sample data" and its caption.
5. "How to get your Up token" opens `api.up.com.au/getting_started` in Safari.
6. "Set up" opens the Up token step, as today.
7. Relaunch without `-ResetFakeSetup`: setup resumes at the Up token step
   (the tour is not shown again), as today.
8. From a fresh reset, "Try with sample data" on page 4 opens sample mode;
   exiting sample mode returns to the tour on page 1.
9. Settings > Run setup again (after finishing setup) opens the tour on page 1
   with Close in the toolbar; Close returns to the tabs.
Screenshots: one per page (four), plus 5-9. Accessibility: every page at the
largest accessibility text size (text scrolls, buttons stay reachable) and in
Dark Mode; VoiceOver labels on the three illustrations.

## Tests
New suite `WelcomeTourTests` in `YNAB ReconcilerTests/YNAB_ReconcilerTests.swift`
(with `.simulatorOnly` if plan 017 is already merged on this branch, otherwise
`@MainActor` only like the rest):
- `pagesAreInOrder`: `WelcomeTourPage.allCases` is `[.welcome, .findsGaps,
  .addsForYou, .whatYouNeed]`.
- `nextStopsAtLastPage`: `next` walks 1→2→3→4 and `.whatYouNeed.next` is nil;
  only `.whatYouNeed.isLast`.
Run `scripts/test.sh WelcomeTourTests GuidedSetupTests SampleModeTests`.
Not a milestone's last plan. Engine tests unchanged and passing.

## To check on the phone
The tour on a real iPhone: page swipes feel right, nothing is cut off at
Gabriel's text size, and the link opens Safari.
