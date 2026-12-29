# Response to 029-covered-purchases

## Status
Done — all ten acceptance criteria pass in the simulator, and all tests pass.

This continues an earlier, stopped session. Its uncommitted work was only section 1 (`YNABClient.swift` and its Networking test). I checked it against the final plan and kept it unchanged. The Mac's copy of the plan file is still the older version, because a dirty tree can't be synced; I worked from `origin/plan/029-covered-purchases` at `da10eb3`.

## Changes
- `TransactionKit/Sources/Networking/YNABClient.swift` — `createTransactions` returns each id once, in order.
- `TransactionKit/Tests/NetworkingTests/NetworkingTests.swift` — test for the repeated id.
- `YNAB Reconciler/CoveredPurchases.swift` (new) — pairs "Cover from" transfers with purchases by amount and time; `CoverInfo`.
- `YNAB Reconciler/ReconcileViewModel.swift` — covered purchases as one row, ticked together; no automatic ticking; YNAB is read again after a send, with every row of the plan's table; `completedSendCount`; the review's rows, entries and what each account will move by; `outstandingAfterCents` removed.
- `YNAB Reconciler/SaverBalances.swift` — the new statuses and the text of the last line.
- `YNAB Reconciler/ReconcileView.swift` — the "Savers" section, "Covered from …" on a row, scroll to the balances and confetti when a send closes the review.
- `YNAB Reconciler/RowDetailView.swift` — the "Covered from a Saver" section.
- `YNAB Reconciler/ReviewSheet.swift` — one row per covered purchase; one bottom card with what will move and Send; the amounts go to the end of the list when they need more than half the sheet.
- `YNAB Reconciler/FakeSharedAccount.swift`, `ContentView.swift` — the fake YNAB remembers sends, with balances that follow; `-FixtureCoveredPurchase` and `-FixtureSendUnclear`.
- `YNAB Reconciler/PreviewData.swift` — follows the removed review fields.
- `YNAB ReconcilerTests/CoveredPurchaseTests.swift` (new), `SharedAccountTests.swift` — the plan's tests.
- `API.md`, `ARCHITECTURE.md` — as in section 10.

## Deviations from the plan
- **The notice after an unclear send.** When only some entries arrived, today's notice would end with "Nothing has been sent yet", which would be false. After an unclear send it now reads "It's in YNAB now, so it won't be sent again." This also holds for later checks of the same review.
- **`totalCents` is gone from `SendReview`**, along with `outstandingAfterCents`: nothing used it once the new lines were in.
- **Without a known YNAB account name** (sample data), the first line reads "YNAB will move", as today.
- **`ARCHITECTURE.md`**: I also corrected the sentence that put the Savers in the balances card, and added `CoveredPurchases` to the file list.
- **The large title stays compact after a send from further down the list.** The balances are at the top of the screen, but the title shows in its small form in the bar.

## Verification
- Build: succeeded on iPhone 18 Pro. Warnings in changed app files: none. `SharedAccountTests.swift` has one about a redundant `#require`, on a line that was there before.
- Release build: succeeded.
- Engine tests: 80 passed, 0 failed (54 + 26). Golden fixtures untouched.
- App tests: 116 passed, 0 failed, in the 11 suites this touches. Not the whole unit plan, since this isn't a milestone's last plan. Added: `CoveredPurchaseTests`, and in `SendCheckTests` every row of the table in section 4 plus a send that leaves entries to sort.
- Simulator checks (iPhone 18 Pro, iOS 27.3):
  1. One row, nothing ticked, Review off — pass — [screenshot](029-covered-purchases/01-one-row-nothing-ticked.png)
  2. "Savers" section, Holiday "Differs by -$62.40" — pass — [screenshot](029-covered-purchases/02-savers-section.png) (the same image as 1)
  3. One tap, "1 selected" — pass — [screenshot](029-covered-purchases/03-one-tap-one-selected.png)
  4. Review: "1 transaction", "Savers in YNAB", "Holiday will move" -$62.40, no 2Up line — pass — [screenshot](029-covered-purchases/04-review-covered-purchase.png)
  5. Send ends on "Reconciled" with confetti, "3 Savers match" and no header — pass — [screenshot](029-covered-purchases/05-reconciled-after-send.png)
  6. The same with `-FixtureSendUnclear` — pass — [screenshot](029-covered-purchases/06-reconciled-after-unclear-answer.png)
  7. No transfer ticked at launch; one tap ticks Holiday — pass — [launch](029-covered-purchases/07a-nothing-ticked-at-launch.png), [ticked](029-covered-purchases/07b-one-tap-ticks-holiday.png)
  8. "2 transactions", the 2Up line, then Holiday's, then Send — pass — [screenshot](029-covered-purchases/08-review-two-transactions.png); largest text: [top](029-covered-purchases/08b-largest-text-review-top.png), [end](029-covered-purchases/08c-largest-text-review-end.png). There, Send is in full view and enabled; I didn't tap it at that size.
  9. "Covered from a Saver" with From, To and Amount — pass — [screenshot](029-covered-purchases/09-covered-from-a-saver.png). The category was confirmed first: see Open questions.
  10. Send only Greengrocer from further down — pass — [before](029-covered-purchases/10a-scrolled-greengrocer-ticked.png), [after](029-covered-purchases/10b-after-send-top-of-main-screen.png). YNAB went from $1,474.75 to $1,390.55 and Difference from $1,465.80 to $1,550.00. Face ID was the simulator's simulated one.
- Accessibility: main screen [largest text 1](029-covered-purchases/13a-largest-text-main-top.png), [2](029-covered-purchases/13b-largest-text-savers.png), [3](029-covered-purchases/13c-largest-text-row.png), [Dark Mode](029-covered-purchases/11-dark-main.png); review [Dark Mode](029-covered-purchases/12-dark-review.png); details [largest text](029-covered-purchases/14-largest-text-details.png), [Dark Mode](029-covered-purchases/15-dark-details.png). Missing labels or layout problems: none.
- Strings: the app has no String Catalog yet, so the new strings are in the code like the others.

## To check on the phone
1. Cover a real purchase: one row, one tick, one send, then "Reconciled".
2. That Up's description starts with "Cover from" for an automatic cover too, if you use them. If not, it shows as two rows and still sends correctly.

## Open questions
1. Until its category is confirmed, tapping a covered purchase opens the category list, as for every other row, so the "Covered from a Saver" section is only reachable after that. Recommendation: keep it, since the row already says "Covered from Holiday".

## Suggestions
- Two purchases of the same amount on the same day, with only one sent: YNAB's entry can be matched to the other one. After an unclear answer the app could then say that YNAB doesn't show it yet, and the next Send could create a duplicate. The check before sending already had this gap; it deserves its own plan.
