# 031 — Suggest the Saver's category for a covered purchase

## Goal
A purchase covered from a Saver suggests the category that Saver's money is
usually spent in, in the suggested style the app already has. The person still
confirms it or chooses another.

## Why
Today the suggestion is the category last used for the payee, and a new payee
has none. When a Saver paid for the purchase, the Saver often says more: every
shop on a holiday belongs to the holiday. It is only a suggestion because it can
be wrong: a Saver can pay for several things, or cover something unrelated.

## Scope
The app and its tests. No engine change, no new setting, nothing new stored.

### 1. `YNAB Reconciler/CategoryHabits.swift`
Learn, from the same YNAB history, the categories of the purchases each Saver
account has covered. A covered purchase in YNAB is a transfer in from another
account and a purchase of exactly the opposite amount, dated the same day or up
to 7 days before the transfer. Closest date first, then YNAB id, each used once.
- If purchases with different categories fit a transfer equally well, it teaches
  nothing.
- Splits and categories that can't be chosen now are left out, as for payees.
- Result: YNAB account id to its categories, the latest first, without repeats.

### 2. `YNAB Reconciler/ReconcileViewModel.swift`
For a row with a `cover`, the **Saver's categories** are the ones learned for
`cover.ynabAccountID`. With none learned, the one category whose name is alike
the Saver's name in Up (`PayeeNames.alike`); if several are alike, none.

`suggestedCategory(for:)`:
1. exactly one Saver category: that one, also when the payee has a usual one;
2. otherwise the payee's usual category, as today;
3. otherwise the Saver's latest category.

`suggestedCategories(for:)`, at the top of the picker: the suggestion first, then
the payee's and the Saver's others, without repeats, three at most. The most
used categories only when there is nothing else, as today.

Rows without a cover don't change. Ready to Assign is never suggested here.

### 3. Look
None of it is new: the diamond, the lavender text and the orange circle, and the
VoiceOver text "Suggested category".

### 4. Debug data
`-FixtureCoveredPurchase`: add a category "Holiday trip" and no history for the
Saver, so that Car Rental, whose payee was last used with Transport, suggests
"Holiday trip".

### 5. Docs
`ARCHITECTURE.md`, where suggestions are described.

## Must not change
- Nothing is categorised or ticked before the person confirms.
- The request sent to YNAB, the engine and the golden fixtures.

## Acceptance criteria
With `-FixtureSharedAccount -FixtureSaverLinks -FixtureCoveredPurchase`:
1. Car Rental suggests "Holiday trip" with the diamond, in lavender, with an
   orange circle, and nothing is ticked.
2. One tap on the circle confirms it: "1 selected".
3. Tapping the row opens the categories with "Holiday trip" first and "Transport"
   second under "Suggested". Choosing Transport replaces the suggestion.
4. With only `-FixtureSharedAccount -FixtureSaverLinks`, Greengrocer still
   suggests Groceries.

## Tests
- Learning: one Saver with one category; with two; a purchase after its transfer
  or 8 days before; two equal purchases with different categories; a split; a
  hidden category; a transfer out.
- Order: one Saver category beats the payee's; with several, the payee's wins and
  the Saver's are in the picker; a new payee gets the Saver's latest.
- Names: one alike, none, two alike.
- Existing suggestion tests unchanged.

Not a milestone's last plan.
