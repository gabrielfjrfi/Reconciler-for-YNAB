# 021 — Ready to Assign for money in

For a deposit, the category picker offers "Ready to Assign" at the top. Today
`YNABClient.fetchCategories` drops every `internal` category, so pay can't be
sent there from the app. Mockup: screen 6.

## Prerequisites
Plan 020 built first (transfer rows must not get a category picker).

## Scope
### 1. `TransactionKit/Sources/Networking/YNABClient.swift`
`fetchCategories` returns a new
`YNABCategoryList { groups: [YNABCategoryGroup], readyToAssign: YNABCategory? }`.
`groups` is filtered as today. `readyToAssign` is the non-deleted category
named exactly `Inflow: Ready to Assign` whose own or group's `internal` flag is
true, returned with the name "Ready to Assign". No such category: nil, and the
app offers nothing extra. Update the protocol and its test and fake
implementations.

### 2. `YNAB Reconciler/ReconcileViewModel.swift`
- Keep `readyToAssign: YNABCategory?` beside `categories`.
- `offersReadyToAssign(for:)`: true only for an `.add` row with a positive
  amount that isn't a Saver transfer, when the category is known.
- `setCategory` ignores Ready to Assign for any other row.
- `selectedCategory(for:)` and `categoryName(for:)` also look there, so the
  tick and the review show "Ready to Assign".
- Never preselect it: a refund belongs in its own category.
- An add row with a positive amount has the detail "Money in" instead of
  "Ready to enter".

### 3. `YNAB Reconciler/RowDetailView.swift`
`CategoryPickerView` starts with a section "Money in" holding "Ready to
Assign", footer "Only shown for money coming in.", when offered. Search
filters it like any other name.

### 4. Debug data, docs
Give `-FixtureSharedAccount` a Ready to Assign category and a few ordinary
ones. `API.md`: Ready to Assign is kept apart from the list and used for
inflows only.

## Must not change
Categories offered for spending; the Credit Card Payments group stays hidden;
the payload shape.

## Acceptance criteria
With `-FixtureSharedAccount -FixtureSaverLinks`:
1. "Transfer from Alex" says "Money in"; its picker starts with "Ready to
   Assign".
2. Choosing it ticks the row, and the review says "Ready to Assign".
3. Greengrocer's picker doesn't show it, and searching "ready" finds nothing.

## Tests
Networking: found in the internal group; absent; deleted; `groups` unchanged.
App: offered for a deposit, not for a purchase or a transfer; `setCategory`
refuses it for a purchase; the payload carries its ID.

## To check on the phone
Send one real deposit to Ready to Assign. YNAB accepts it and the amount
appears in Ready to Assign. Existing entries in YNAB use this category, but
creating one through the API hasn't been tried.
