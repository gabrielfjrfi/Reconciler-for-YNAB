# 024 — Simpler entries, category cards and learned categories

## Goal
Reconcile feels more like an app and less like a tool. Entries are simpler, one
tap goes where the entry needs you, categories open in a card, and places you
have used before arrive with their usual category, ready to confirm.

## Why
The owner's redesign, agreed screen by screen on 2026-12-27. Mockup: the canvas
"Reconciler redesign: screens and flows". The gradient, colours, tabs, balances,
pull to refresh, refresh pop-up and confetti stay as they are.

The owner asked for this plan to be implemented by the coordinator.

## Scope
The app target, its tests and the docs. Nothing under `TransactionKit/`
except the names of two groups in `SPEC.md`.

### 1. `YNAB Reconciler/CategoryHabits.swift` (new)
A value built from the reconciled YNAB account's transactions and the categories
that can be chosen now. For a payee name (ignoring case, accents and extra
spaces) it returns the categories used with it, latest first. It also returns
the categories used most. Transfers, splits, entries without a category and
hidden or deleted categories don't count.

### 2. `YNAB Reconciler/ReconcileViewModel.swift`
- A refresh also reads the last 12 months of the same YNAB account, uncached.
  If that read fails, the refresh still succeeds and habits come from the
  entries already fetched. These extra entries never reach the engine.
- `suggestedCategory(for:)`: the category last used for the row's payee, for a
  sendable row with no category yet. Never for a transfer. Ready to Assign only
  where `offersReadyToAssign` allows it.
- `suggestedCategories(for:)`: up to three for the picker. For a payee never
  used, the three categories used most, and none for money in.
- A suggestion never sets a category and never ticks a row by itself.
  `toggleSelection` on a suggested row is the confirmation: it sets the
  category and ticks the row.
- Labels: "Correct the amount" becomes "These amounts don't match"; "Check these
  yourself" becomes "In YNAB, but not in Up".

### 3. `YNAB Reconciler/ReconcileView.swift`
- An entry shows its name, a second line, its signed amount and its date. No
  chevron, no divider. The second line is the category; a lavender suggestion
  with a sparkle; or, in orange, "Choose a category", "What was this for?",
  "Two purchases fit equally. Choose one." or "This Saver isn't linked yet".
- The radio button works as before. On a suggested row it is an empty orange
  circle that confirms.
- One tap: no category opens the category card; no purchase opens the purchase
  picker; no Saver link opens Saver links; a complete entry opens its details.

### 4. `YNAB Reconciler/RowDetailView.swift`, `YNAB Reconciler/ReviewSheet.swift`
- The category picker is a card that slides up, titled with the entry, with the
  search bar always visible and "Suggested" (in the button orange) on top.
- Review rows show "Category · date" and a signed amount.

### 5. Dates
"Today" for today and an actual date ("4 Jan") for everything else, on every
screen. The year is added when the date is more than six months away. Sentences
about corrections use the full date, because the person looks for it in YNAB.

### 6. Savers (added 2026-12-27)
Replaces the "Savers" section of plan 022. In the balances card, under the
balances: "✓ 7 Savers match" on one line, which opens the full list on a tap.
A Saver that differs, waits for a transfer or isn't linked gets its own row, as
worded today, followed by "✓ 6 other Savers match". `SaverSummary` in
`SaverBalances.swift` splits them; the comparison itself doesn't change.

### 7. The title says where you stand (added 2026-12-27)
Reconcile's large title comes from `ReconcileViewModel.resultTitle`:
"4 to sort" while there are rows to handle; "$25.00 apart" when there are none
but the balances differ; "Reconciled" when the difference is $0.00 and
nothing is left. "All sent" covers the moment after a send, when only the
balances are out of date. Before a refresh it stays "Reconcile", as does the tab.

"No gap between UP and YNAB." keeps its place below the balances, but it and the
confetti appear only together with the title "Reconciled".

## Must not change
The engine, its fixtures, the payload, the check before sending, the pushed log,
what can be sent, and automatic ticking of linked transfers. No widgets,
reminders or notifications.

## Acceptance criteria
With `-FixtureSharedAccount -FixtureSaverLinks`:
1. Greengrocer shows "Groceries" in lavender with a sparkle and an empty orange
   circle. It isn't counted as selected.
2. Tapping the circle ticks it and the category turns grey.
3. Tapping "Transfer from Alex" opens the category card, with "Ready to Assign"
   under "Money in". Choosing it closes the card and ticks the row.
4. Tapping a complete entry opens Transaction details.
5. Tapping "Transfer to Car" opens Saver links.
6. Review shows "Groceries · 4 Jan" and the button says "Send to YNAB".
7. The balances card shows Rainy day, Car and Holiday, then "1 other Saver
   matches"; tapping that line shows Home.
   The title says "5 to sort".
With `-FixtureData`, after a refresh:
8. The four groups use the new names and an unpaired repayment says "What was
   this for?" or "Two purchases fit equally. Choose one.".

## Tests
`CategoryHabitsTests` and `SuggestedCategoryTests`: latest wins; name
normalising; what doesn't count; nothing is ticked without a confirmation;
confirming sets and ticks; changing the payee changes the suggestion; Ready to
Assign only for money in; a failed history read doesn't fail the refresh; dates.
The whole unit plan runs.

## To check on the phone
Real payees get the right suggestion after a refresh.
