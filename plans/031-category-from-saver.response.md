# Response to 031-category-from-saver

## Status
Done — all four acceptance criteria pass in the simulator, and the engine tests and the app suites it touches pass.

## Changes
- `YNAB Reconciler/CategoryHabits.swift` — learns, per YNAB account, the categories of the purchases it covered (`categoryIDs(coveredFrom:)`), the latest first.
- `YNAB Reconciler/ReconcileViewModel.swift` — a row with a cover also looks at its Saver's categories: learned, or else the one category named like the Saver. `suggestedCategory(for:)` and `suggestedCategories(for:)` share one order.
- `YNAB Reconciler/FakeSharedAccount.swift` — "Holiday trip" in the "Everyday" group, only with `-FixtureCoveredPurchase`.
- `YNAB ReconcilerTests/SuggestedCategoryTests.swift` — new suites `CoveredCategoryTests` (learning) and `CoveredSuggestionTests` (order, names, picker, no cover, Ready to Assign).
- `YNAB ReconcilerTests/CoveredPurchaseTests.swift` — one expectation, see below.
- `ARCHITECTURE.md` — "Suggested categories".

## Deviations from the plan
None in what it asks for. Points it left open, and what I chose:
- **Splits and unavailable categories take part in the pairing but teach nothing.** Otherwise a transfer that covered a split could be credited to another purchase of the same amount a few days earlier.
- **A doubtful purchase stays doubtful.** When two purchases with different categories fit a transfer equally well, a second transfer that fits both equally well teaches nothing either, even though one of them has been used by then.
- **"The latest first"** goes by the date of the transfer that covered the purchase.
- **One existing test changed**: `CoveredPurchaseTests.bothAreTickedAndUntickedTogether` uses the `-FixtureCoveredPurchase` data, so confirming now gives "Holiday trip" instead of "Transport" (criteria 1 and 2). The tests in the existing suggestion suites are unchanged.

## Verification
- Build: succeeded on iPhone 18 Pro. Warnings in changed files: none.
- Release build: succeeded, no warnings in the app's code.
- Engine tests: 84 passed, 0 failed (58 + 26). Engine and golden fixtures untouched.
- App tests: 88 passed, 0 failed, in the 8 suites run: CategoryHabits, CoveredCategory (new), CoveredSuggestion (new), SuggestedCategory, CoveredPurchase, SendCheck, SharedAccount, SaverLinks. Not the whole unit plan, since this isn't a milestone's last plan.
- Simulator checks (iPhone 18 Pro, iOS 27.3):
  1. Car Rental suggests "Holiday trip" with the diamond, in lavender, with an orange circle; "0 selected" — pass — [screenshot](031-category-from-saver/01-suggests-holiday-trip.png)
  2. One tap on the circle: "1 selected", and "Holiday trip" is now a normal grey line without the diamond — pass — [screenshot](031-category-from-saver/02-one-tap-confirms.png)
  3. Tapping the row opens the categories with "Holiday trip" first and "Transport" second under "Suggested" — pass — [picker](031-category-from-saver/03a-picker-holiday-trip-first.png). Choosing Transport replaces the suggestion and ticks the row, as any chosen category does today — pass — [after](031-category-from-saver/03b-transport-chosen.png)
  4. Without `-FixtureCoveredPurchase`, Greengrocer still suggests Groceries — pass — [screenshot](031-category-from-saver/04-greengrocer-groceries.png)
- Accessibility: largest text size, [list](031-category-from-saver/06-largest-text.png) and [picker](031-category-from-saver/07-picker-largest-text.png); Dark Mode, [list](031-category-from-saver/05-dark-mode.png) and [picker](031-category-from-saver/08-picker-dark-mode.png). Missing labels or layout problems: none. VoiceOver reads "Suggested category: Holiday trip", and the circle "Confirm Holiday trip for Car Rental".
- Strings: no new user-facing strings.
- Built with `scripts/test.sh build` and `xcodebuild`, not Xcode's MCP tools.

## To check on the phone
1. With real history, a purchase covered from a Saver: does the suggested category make sense for that Saver?

## Open questions
None.

## Suggestions
None.
