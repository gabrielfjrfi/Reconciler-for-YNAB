# 015 — Choose the purchase for an unmatched repayment

## Goal

When a repayment in "Enter your half" has no purchase selected, the owner can
tap it and choose the purchase themselves (or say it is not a split), straight
from the Reconcile screen.

## Why

Pass 4 (SPEC.md §3, §5) gives each partner repayment a shortlist of
purchases, but pre-selects one only when a single candidate has the best
evidence band. A tie (two bills of the same amount, both "exactly half") or a
shortlist with no band leaves nothing selected. That row reads "Needs a
purchase selection", yet it has no chevron and does not respond to taps:

- `ActionRowContainer` (`ReconcileView.swift`) only makes a row tappable when
  `row.isSendable` or the row is an amend or query.
- `shareRow` (`ReconcileViewModel.swift`) sets `isSendable` to false when no
  purchase is chosen.
- The split picker is only reachable from `RowDetailView` ("Review split
  match"), which is only reachable from a tappable row.

So the one row that most needs the picker is the only one that cannot open
it. Seen on a device with a real $59.99 repayment, 2026-12-20.

The engine already supports the choice (`SplitDecision.purchase`,
`selectCandidate`, `rejectSplit`); this is an app-only change.

## Scope

### 1. `YNAB Reconciler/ReconcileView.swift`

In `ActionRowContainer`, a row with `kind == .share` and `isSendable == false`
(no purchase chosen) becomes tappable:

- Tapping the row label, or a chevron on the right (same layout as the
  existing `CategorySelectionLink`: divider, 52-pt wide orange chevron),
  presents `SplitPickerView(model: model, depositID: row.id)` **as a sheet**
  (`.sheet`), not a navigation push. `SplitPickerView` already has its own
  `NavigationStack`, title "Choose purchase" and a Done button.
- `ActionRowLabel` gets a new status `.purchaseRequired`, shown like
  `.categoryRequired` (caption, medium weight, orange) with the text
  `Purchase required`. Use it for these rows.
- No send selection circle on these rows (unchanged: they are still not
  sendable).
- Accessibility: label `Choose the purchase for <row.title>`, hint
  `Opens the ranked purchases this repayment could belong to`.

Rows that already have a purchase selected keep today's behaviour exactly
(detail screen, "Review split match" inside it).

### 2. `YNAB Reconciler/ReconcileViewModel.swift`

In `shareRow`, when no purchase is chosen, the detail text changes from
`Needs a purchase selection` to:

- `Two purchases fit equally. Choose one.` when the block is `tied`
- `Choose the purchase it repays` otherwise

Nothing else in the view model changes.

### 3. After a choice

No new code expected, but verify: choosing a candidate in the sheet dismisses
it, the reconciler re-runs, the row now shows the purchase, your share,
`Paired with repayment from …`, a send circle and `Category required`.
"Not a split" dismisses the sheet and the purchase and repayment appear as
separate rows in "Enter in YNAB". Totals and the balance identity stay green
throughout (SPEC.md §7: re-pairing never changes the totals).

### 4. Tests — `YNAB ReconcilerTests/YNAB_ReconcilerTests.swift`

Using the edge fixture (`-FixtureData` data, as existing tests do):

- The tied block (deposit `d24d7cf8-…`, $25.00) produces a share row with
  `isSendable == false` and detail `Two purchases fit equally. Choose one.`
- The unbanded block (deposit `c32921fc-…`, $7.77, nothing selected) produces
  detail `Choose the purchase it repays`.
- `selectCandidate` on the tied block with one of its two candidates makes
  that row sendable with the chosen purchase's description as title, and
  `identityHolds` stays true.
- `rejectSplit` on it removes the share row and adds both the repayment and
  the purchase to the "Enter in YNAB" group; `identityHolds` stays true.

## Must not change

- Anything under `TransactionKit/`, `Fixtures/`, `SPEC.md`.
- `SplitPickerView.swift` (it already does what is needed; if it truly needs a
  change to work as a sheet, stop and say why under Open questions).
- Behaviour of rows that have a purchase selected, add rows, amend rows,
  query rows and sent rows.
- Which candidates the picker offers (the shortlist only; choosing a purchase
  outside the shortlist is a separate, later engine change).

## Acceptance criteria

Run with `-FixtureData` on the newest iPhone simulator.

1. In "Enter your half", the $25.00 tied repayment shows
   `Two purchases fit equally. Choose one.`, an orange `Purchase required`,
   and an orange chevron. Screenshot.
2. Tapping the row opens the "Choose purchase" sheet listing both joint-best
   candidates, nothing selected. Screenshot.
3. Choosing one dismisses the sheet; the row now shows that purchase, your
   share $25.00, a send circle and `Category required`. The balance warning is
   absent. Screenshot.
4. Reopen it (row → details → "Review split match"), tap "Use recommended
   match": the row returns to the state in criterion 1. Screenshot.
5. Tap the row again and choose "Not a split": the sheet closes, the share
   row is gone and the purchase and repayment appear in "Enter in YNAB".
   Screenshot.
6. The unbanded $7.77 repayment (nothing selected, not tied) shows
   `Choose the purchase it repays` and opens the same sheet. Screenshot.
7. VoiceOver label of a row from criterion 1 reads
   `Choose the purchase for …` (Accessibility Inspector screenshot is fine).

## Tests

- `swift test --package-path TransactionKit`: all pass, unchanged count.
- App tests: the four tests in Scope §4 added; all pass.
- Debug and Release builds succeed; list warnings in changed files.
