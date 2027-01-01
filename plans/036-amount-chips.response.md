# Response to 036-amount-chips

## Status
Done. All 9 acceptance criteria pass on the simulator, and so does the addition 036b (the X icon).

## Changes
- `TransactionKit/Sources/Networking/YNABClient.swift` — `YNABCategoryBalance`; `fetchCategoryBalances` also reads the two target fields.
- `TransactionKit/Tests/NetworkingTests/NetworkingTests.swift` — one new test with eight cases for underfunded; two tests updated for the new type.
- `YNAB Reconciler/AmountChip.swift` (new) — the four states, their spoken text and the chip itself.
- `YNAB Reconciler/AppTheme.swift` — the eight colours.
- `YNAB Reconciler/RowDetailView.swift` — chips in the category card.
- `YNAB Reconciler/SendResult.swift` — larger chip, bar in the chip's colour, no "was" or "Overspent" line; unused code removed.
- `YNAB Reconciler/ReconcileViewModel.swift` — the new type; amounts around a send are compared by cents only.
- `YNAB Reconciler/FakeSharedAccount.swift`, `SampleData.swift`, `FakeSetupData.swift` — made-up amounts with every state.
- `YNAB ReconcilerTests/CategoryAmountTests.swift`, `YNAB_ReconcilerTests.swift` — new and updated tests.
- `API.md`, `ARCHITECTURE.md`, `docs/privacy.md` — as the plan says.

## Deviations from the plan
None. Decisions where the plan left room:
- On the card after a send, VoiceOver says "underfunded" right after the amount and before "was": "Transport, $20.00 left to spend, underfunded, was $45.00". At the end it would seem to describe the old amount.
- An overspent category that is also underfunded is red, so VoiceOver says only "overspent by".
- The chip's text is `.callout` in the category card and `.title2` after a send. Category rows are about 1 point taller than without amounts.
- At accessibility text sizes, an amount too long for the line gets smaller instead of being cut. None in the fixture needed it.
- In the fixture, Holiday trip has a snoozed target that needs money, so after a send it must stay green. It does.

## Verification
- Build: succeeded on iPhone 18 Pro. Warnings in changed app files: none. One in a changed test file, on a line this plan didn't change: `YNAB_ReconcilerTests.swift:349`.
- Release build: succeeded, on the finished code with 036b.
- Core tests: 104 passed, 0 failed (72 and 32). The package hasn't changed since.
- App tests, whole unit plan on the finished code with 036b: 281 passed, 0 failed. Added: `anotherTargetDoesntCountAsAnotherAmount`, `theChipSaysWhatTheAmountMeans`. Extended: the spoken lines, and the fixture and sample mode having every state.
- Simulator checks (iPhone 18 Pro):
  1. Category card for Greengrocer: one or more chips of each of the four states, "Left to spend" once — pass
  2. Searching "po" keeps the chips, and the heading moves to the first group — pass
  3. Sent as Groceries: "1 sent", green $265.80, green bar about three quarters full, no "was" — pass
  4. Sent as Eating out: red -$21.70, empty track, no "Overspent" — pass
  5. Sent as Transport: red -$39.20. Interest into two categories: chips without bars — pass
  6. `-FixtureCategoryAmountsFail`: no chips, no message in the category card — pass
  7. Sample mode: chips of all four states — pass
  8. Largest text size with Dark Mode: both cards hold, $1,514.35 isn't cut, and the overspent result card holds — pass
  9. Chip colours in the screenshot: exactly `#BF2E3B`, `#F6C91D`, `#3C3E53` and `#77BA21` — pass
- Screenshots: [category card](036-amount-chips/01-category-card.png), [card after a send](036-amount-chips/02-sent-card.png)
- Accessibility: largest text size and Dark Mode checked on both cards; labels read from the accessibility tree; no missing labels or layout problems. With "Differentiate Without Color" on, the yellow chip has its symbol. VoiceOver itself wasn't run.
- Strings: the app has no String Catalog yet; new text is in the code, like the rest.

## 036b
The "Close" button is now an X (`xmark`, labelled "Close") in the category card, the review and Set up. Position, action and colour are unchanged. "Done" stays.

- Files: `RowDetailView.swift`, `ReviewSheet.swift`, `SetupView.swift`, one line each.
- It shows and closes in all three. Set up was checked with `-FakeSetupData`, after finishing setup and choosing "Run setup again" — pass
- In the review it is dimmed while sending, and a tap on it then does nothing — pass
- The accessibility label is "Close" in all three, and "disabled" while sending — pass
- Largest text size with Dark Mode, all three — pass
- Screenshots: [review](036-amount-chips/03-review-send.png), [Set up](036-amount-chips/04-set-up.png). The category card's is above.

## To check on the phone
1. The chips in the category card have the same colours as in the YNAB app, yellow ones and snoozed targets included.
2. After a real send, the card shows the new amount as a chip with its bar.
3. The X closes the category card, the review and Set up.

## Open questions
None.

## Suggestions
- The grey chip's text has a contrast of about 3.9 to 1, under the usual 4.5 to 1. It is YNAB's own pair of colours, so I left it as the plan says.
