# Response to 035-category-money-left

## Status
Done. All 12 acceptance criteria pass on the simulator; a few small accessibility checks weren't made (see Verification).

## Changes
- `TransactionKit/Sources/Networking/YNABClient.swift` — `fetchCategoryBalances`, which reads what each category has left in a month.
- `TransactionKit/Tests/NetworkingTests/NetworkingTests.swift` — two tests for it.
- `YNAB Reconciler/ReconcileViewModel.swift` — reads the amounts at refresh, at the check before sending and after the send; keeps the result until the card closes.
- `YNAB Reconciler/SendResult.swift` (new) — the result card: "1 sent", each category's new amount, "was", and the bar.
- `YNAB Reconciler/ReviewSheet.swift`, `ReconcileView.swift` — the review turns into the result card; swiping it down equals Done.
- `YNAB Reconciler/RowDetailView.swift` — amounts and the "Left to spend" heading in the category card.
- `YNAB Reconciler/FakeSharedAccount.swift`, `ContentView.swift`, `SampleData.swift`, `FakeSetupData.swift` — made-up amounts, and `-FixtureCategoryAmountsFail`.
- `YNAB ReconcilerTests/CategoryAmountTests.swift` (new) — app tests.
- `YNAB ReconcilerTests/SharedAccountTests.swift`, `YNAB_ReconcilerTests.swift` — see Deviations.
- `API.md`, `ARCHITECTURE.md`, `PRODUCT.md`, `docs/privacy.md`, `plans/README.md` — as the plan says.

## Deviations from the plan
- The plan says existing tests may only gain the new request. Two request lists did. Two fake clients also needed the new method to compile, and the test that an unauthorized send isn't retried now accepts one or two requests instead of exactly one: the amounts are read at the same time as the check, and that read may be cancelled before it starts. The test still requires every request to use the old sign-in.

Decisions where the plan left room:
- Around a send, each read of the amounts is tried once, for at most 5 seconds, so that it can't hold up the send for long.
- The amounts are read once more, after 3 seconds, only when none of the categories that should have changed has changed. If that second read fails, the first is used.
- "1 sent" is ordinary text with a heading trait, not a navigation title, so that VoiceOver can be moved to it.
- VoiceOver says "overspent by $21.70" for a negative amount.

## Verification
- Build: succeeded on iPhone 18 Pro. I saw no warnings in changed app files. Two warnings are in test files, on lines this plan didn't change: `SharedAccountTests.swift:682` and `YNAB_ReconcilerTests.swift:349`.
- Release build: succeeded, on the finished code.
- Core tests: 103 passed, 0 failed (72 and 31). The package hasn't changed since.
- App tests, whole unit plan on the finished code: 279 passed, 0 failed.
- Simulator checks (iPhone 18 Pro):
  1. Amounts in the category card, zero grey, negative orange, no Ready to Assign for Greengrocer — pass
  2. Searching keeps the amounts and the heading moves — pass
  3. Greengrocer sent: "1 sent", Groceries $265.80, "was $350.00", bar about three quarters; Done returns to the updated main screen — pass
  4. With the interest: "3 sent", the review's own count; each category once, no bar on those that went up — pass
  5. Another entry's category card then shows Groceries at $265.80 — pass
  6. Greengrocer under Eating out: -$21.70 in orange, "Overspent" — pass
  7. Swiping the card down equals Done, and the confetti plays after it — pass
  8. Only transfers: the review closes without a result card — pass
  9. `-FixtureCategoryAmountsFail`: no amounts, no message; the send works and the review closes — pass
  10. `-FixtureSendUnclear`: the result card appears once the send is found — pass
  11. Sample mode: amounts in the category card; the dry run sends nothing and shows no result card — pass
  12. Largest text size with Dark Mode: both cards hold, with each amount under its name — pass
- During these checks I fixed two looks: the category card's headings were too faint, and "1 sent" sat 4 points too far right. Checks 1 to 3 and 5 were made before the second fix, which only moves that title.
- Screenshots: [category card](035-category-money-left/01-category-card.png), [result card](035-category-money-left/02-result-card.png)
- Accessibility: labels were read from the accessibility tree. Not checked: VoiceOver itself, including whether it moves to "1 sent"; Reduce Motion; and an overspent category on the result card at the largest text size.
- The simulator stopped responding once. `scripts/test.sh restart-simulator` failed the first time and worked about a minute later.
- Strings: the app has no String Catalog yet; new text is in the code, like the rest.

## To check on the phone
1. The amounts in the category card are the ones in the YNAB app.
2. After a real send, the new amount matches YNAB.
3. If you use VoiceOver: after a send, it reads "1 sent" first.

## Open questions
None.

## Suggestions
- If the amounts can't be read after a send, or only part of a send arrives, the category card keeps the older amounts until the next refresh. Hiding them until then would be safer.
