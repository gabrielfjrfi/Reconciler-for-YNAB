# 029 — A purchase covered from a Saver is one thing

## Goal
A purchase covered from a Saver shows as one row, with one tick. Sending it
says "Reconciled" without a second refresh, and the false warning after a
successful send is gone. Nothing is ticked before the person ticks it, and a
Saver that doesn't match says by how much.

## Why
On 2026-12-29 the owner covered a card payment from a Saver. The app showed two
rows with the cover already ticked, "Matches after 1 transfer" without an
amount, and, after sending, "YNAB may have received these" although YNAB had
saved both entries.

**The cause of the warning is proven.** `confirmSend` requires as many ids in
`transaction_ids` as entries sent. For a transfer, YNAB repeats the same id.
Measured against the live API on 2026-12-29, with test entries deleted
afterwards:

| Sent | HTTP | `transaction_ids` | Different ids | `transactions` |
|---|---|---|---|---|
| 1 purchase | 201 | 1 | 1 | 1 |
| 1 transfer | 201 | 2 | 1 | 1 |
| 1 purchase + 1 transfer | 201 | 3 | 2 | 2 |

So every send with a transfer in it ended in the warning, and wasn't logged as
sent. The tests missed it because their fake YNAB returns one id per entry.

Mockup, final design approved 2026-12-29 after a first build was stopped: https://claude.ai/artifact/7PagL6V8sgJDvtRnEBCFqg

## Scope
Networking, the app and their tests. The reconciliation engine doesn't change:
a cover stays a linked move matched in pass 1t, and a covered purchase is still
two entries in YNAB.

### 1. `TransactionKit/Sources/Networking/YNABClient.swift`
`createTransactions` returns each id once, in order of first appearance. Its doc
comment says why. `confirmSend` keeps comparing that count with the number of
entries sent: fewer (or more) is still an unclear answer.

### 2. `YNAB Reconciler/CoveredPurchases.swift` (new)
A pure function that pairs covers with purchases. Up's API has no field that
links them, so:
- A **cover** is an `.add` row with a `.linked` transfer, money in, whose Up
  description starts with "Cover from " (ignoring case).
- Its **purchase** is an `.add` row with no transfer, of exactly the opposite
  amount, created at or before the cover (`UpTransaction.createdAt`, compared
  as moments in time).
- Neither is in the pushed log.
- Closest in time first, ties by Up id, each used once.

Anything else stays as separate rows: a partial cover, a purchase already in
YNAB, a purchase in "Enter your half". A wrong pairing between two purchases of
the same amount can't change what YNAB gets, because both entries are sent as
they are.

### 3. `YNAB Reconciler/ReconcileViewModel.swift`, rows
- `ActionRow.cover: CoverInfo?`: the cover's Up id, the Saver's name as Up
  shows it, the YNAB account id and name, and its cents. The purchase keeps its
  own `id`, `title`, `date` and `balanceEffectCents`, so the category rules and
  Ready to Assign work as before.
- `actionGroups` leaves out the paired cover's own row. Subtotals add
  `balanceEffectCents` and the cover's cents.
- Code that needs every entry (`sendableRows`, `saverBalances`,
  `installReconciliation`, `prepareReview`, "already pushed" in `makeReview`)
  uses the rows before pairing.
- A covered purchase and its cover are ticked and unticked together, by the
  circle and by choosing or clearing a category. After every reconciliation, a
  paired cover is ticked only if its purchase is.
- "N to sort" and "N selected" count a covered purchase once.
- Remove `selectNewTransfers` and `autoSelectedTransferIDs`. A linked transfer
  on its own still needs no category, but the person ticks it. This replaces
  the automatic ticking from plan 020.

### 4. `ReconcileViewModel.swift`, after the send
Once the create request has left, the app reads YNAB again itself:
`fetchTransactions` from the same start date and `fetchAccounts`, together.
Reconcile the Up transactions in memory against the result. An entry has
**arrived** when `removalReason` for its row is `.alreadyInYNAB`.
`isSending` stays true meanwhile, with the button reading "Checking YNAB…".

| Answer to the create | Reading YNAB again | Result |
|---|---|---|
| Clear success | everything arrived | Log, install the new results and YNAB balances, close the sheet |
| Clear success | something isn't there yet | Read once more after 3 seconds, then close the sheet either way: what arrived is installed, the rest shows under "Sent" |
| Clear success | fails | Log and close the sheet, as today: the rows show under "Sent" |
| Unclear | everything arrived | Same as a clear success |
| Unclear | some arrived | The review without those rows, as the check before sending does today |
| Unclear | none arrived | Read once more after 3 seconds; still none: "YNAB doesn't show these yet. Tap Send to try again: the app checks first." |
| Unclear | fails | Today's `maybeSentMessage` |
| Refused | not read | Today's messages |

- This holds for every send, not only one that leaves nothing to do. When
  entries are still to sort, the sheet closes on the main screen with the new
  balances, Savers and remaining entries, without a pull.
- When a send closes the review, the main screen scrolls to the top, so that
  the balances are what the person sees first.
- Log and save the pushed log **before** reading again on a clear success.
- "Install" sets `ynabTransactions`, `ynabAccounts` and the YNAB side of
  `accountBalances`, then runs `installReconciliation`. Up's side and
  `lastRefreshDate` stay, since Up wasn't read.
- A 401 while reading again never hides a clear success.
- Use an injectable delay, so that tests don't wait.
- A new observable value changes when a send closes the review.
  `ReconcileView` shows the confetti on it when `hasNoDiscrepancies`, as it
  does for a refresh.

### 5. `YNAB Reconciler/SaverBalances.swift`
Statuses become: `.unlinked`, `.matches`, `.matchesAfterRefresh` (the difference
is explained by transfers in the "Sent" group alone) and
`.differs(cents: Int)`, which replaces `.matchesAfterTransfers`, `.moreInUp` and
`.moreInYNAB`. `cents` is the plain Up − YNAB, with nothing taken into account,
so it always agrees with the two balances under it and with "Difference" above.
Order: differs, unlinked, after refresh, matches.

### 6. `YNAB Reconciler/ReconcileView.swift`
- The Savers leave the balances card and get their own section below it: the
  header "Savers", in the style of "Enter in YNAB", then a card in
  `AppTheme.featureCard`. The balances card keeps only 2Up, YNAB and Difference.
  - A line for each Saver that doesn't match: its name and status, then "Up $…"
    and "YNAB $…", as today.
  - Last, the line for the rest, which still opens and closes: "5 others match"
    ("1 other matches"). When all match it is the section's only line, "7 Savers
    match", without the header.
  - No Savers to show: no section, as today.
- `.differs` reads "Differs by -$62.40" or "Differs by $12.40", in orange, with
  a word joiner so the sign stays with the amount.
- A covered purchase shows its own amount, date and category line, and under
  the category "Covered from Holiday" with `arrow.left.arrow.right`, in the
  secondary colour. VoiceOver reads it as part of the row.

### 7. `RowDetailView.swift`
For a covered purchase, a section "Covered from a Saver" under the category:
From, To, Amount, and the footer "This is sent to YNAB with the purchase, as a
transfer."

### 8. `ReviewSheet.swift` and `SendReview`
- A covered purchase is one row, the purchase, as in the list: payee, category ·
  date, -$62.40, and "Covered from Holiday" under it. The transfer has no row of
  its own, but it is in the request and in the dry run's JSON.
- It counts as one transaction in `countLabel`, "Send the other N" and the
  "already in YNAB" counts.
- If the check before sending takes out one half of a pair, each half is shown
  as an ordinary row in its own place, and the notice says which was taken out.
- What moves in YNAB stays in today's card pinned at the bottom, the same card
  as Send. In that one card, from top to bottom:
  - "YNAB <the everyday account's exact name in YNAB> will move" and the amount.
    It replaces today's "YNAB will move". No line when it moves by $0.00.
  - A small heading, "Savers in YNAB", in the secondary colour, then a line for
    each Saver account with a transfer in the review: "<its exact name in YNAB>
    will move", with the opposite of the entry's sign. Several entries for one
    account are added up, and an account that moves by $0.00 has no line. No
    lines: no heading. A thin divider separates it from the line above, if any.
  - The Send button.
- "Outstanding afterwards" goes, from every review and dry run: the main screen
  shows it after the send. Remove `outstandingAfterCents`
  and its two checks in `SharedAccountTests`, keeping the rest of that test.
- Names wrap and never truncate. When the movements would take more than about
  half the screen (many Savers or very large text), they move to the end of the
  list and the pinned card holds only Send.
- Put the lines in a testable property of `SendReview`.

### 9. Debug data, `FakeSharedAccount.swift`, `ContentView.swift`
- The fake transport remembers what was posted. Later reads return it, with
  account balances that follow, and a transfer's id is repeated in
  `transaction_ids`, as in YNAB.
- `-FixtureCoveredPurchase`, with `-FixtureSharedAccount -FixtureSaverLinks`:
  only a -$62.40 purchase "Car Rental" (category suggested from history), a
  +$62.40 "Cover from Holiday" two minutes later, an everyday difference of
  $0.00, and Holiday $62.40 lower in Up. Every other linked Saver matches, and
  Car is "Not in YNAB" here, so nothing else is left to sort. Face ID is skipped.
- `-FixtureSendUnclear`, added to that: the first create is saved but answers
  500.

### 10. Docs
- `API.md`: `transaction_ids` repeats the id of a transfer; count different ids.
- `ARCHITECTURE.md`, "Sending" and "Duplicate protection": covered purchases,
  nothing ticked automatically, reading YNAB again after a send.

## Must not change
- `Reconciliation.swift`, `YNABPayloadBuilder.swift`, `SPEC.md` and the golden
  fixtures. The JSON of a request.
- The check before sending, Face ID, and never repeating a create by itself.
- The pushed log's format. Both Up ids of a covered purchase are logged.
- `lastRefreshDate` changes only after a real refresh.

## Acceptance criteria
With `-FixtureSharedAccount -FixtureSaverLinks -FixtureCoveredPurchase`:
1. "1 to sort", one row: Car Rental, -$62.40, its suggested category and
   "Covered from Holiday". Nothing is ticked, and Review is off.
2. Under the balances card, the "Savers" section shows Holiday, "Differs by
   -$62.40", with both balances.
3. One tap on the circle confirms the category: "1 selected".
4. Review shows "1 transaction", one row with "Covered from Holiday". In the
   card at the bottom: "Savers in YNAB", Holiday's exact YNAB name "will move" -$62.40,
   and Send. There is no line for 2Up and no "Outstanding afterwards".
5. Send closes the sheet and shows "Reconciled", one line saying that the
   Savers match, without the "Savers" header, "No gap between 2Up and YNAB." and the
   confetti, with no refresh and no warning.
6. With `-FixtureSendUnclear` as well, criterion 5 gives the same result.

With `-FixtureSharedAccount -FixtureSaverLinks`:

7. No transfer is ticked at launch, and one tap ticks Holiday.
8. With Greengrocer and Holiday ticked, the review says "2 transactions". In
   the card at the bottom: "YNAB 2Up will move", then "Savers in YNAB" with Holiday's
   line, then Send. At the largest text size every line can be read and Send can
   be tapped.
9. Tapping the covered purchase (first set of arguments) shows "Covered from a
   Saver" with From, To and Amount.
10. With the second set of arguments, scroll down, tick only Greengrocer and
    send. The sheet closes on the top of the main screen: YNAB's balance and
    Difference have moved by Greengrocer's amount, Greengrocer is gone, and
    Holiday is still there to sort, with no refresh.

## Tests
- Networking: a repeated id is returned once; `[a, b, b]` for two entries gives
  two.
- `CoveredPurchaseTests` (new): a pair; a cover older than the purchase; another
  amount; two equal purchases with one and with two covers; an unlinked Saver; a
  transfer in without "Cover from"; a logged half isn't paired; ticking,
  unticking and clearing the category move both; the request holds both entries,
  equal to those of the unpaired rows; subtotals and `identityHolds`.
- `SendCheckTests`: the fake YNAB repeats a transfer's id and remembers posts.
  Every row of the table in section 4, checking the pushed log, the number of
  POSTs (always one per tap) and the message. Also a send that leaves entries to
  sort: balances and rows are the new ones, and the review is closed. The "only-one" case stays an
  unclear answer.
- `SaverBalanceTests`: the new statuses, both signs, and the texts of the last
  line.
- `SendReview`: counting; the account lines, including an account at $0.00, two
  entries for one account, and one half taken out.
- `SaverLinksTests`: replace `linkedMovesAreTickedAndNeedNoCategory` and
  `anUntickedTransferStaysUnticked` with tests that a linked move starts
  unticked, needs no category and keeps the person's choice after reconciling
  again.
- `uncertainResultsNeverSayNothingWasSent` still holds: no unclear result ever
  claims that nothing was sent.

Not a milestone's last plan.

## To check on the phone
1. Cover a real purchase: one row, one tick, one send, then "Reconciled".
2. That Up's description starts with "Cover from" for an automatic cover too, if
   you use them. If not, it shows as two rows and still sends correctly.
