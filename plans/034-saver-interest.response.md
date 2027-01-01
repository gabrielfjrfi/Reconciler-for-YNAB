# Response to 034-saver-interest

## Status
Done. All eight acceptance criteria pass on the simulator; two small parts of the accessibility check weren't looked at (see Verification).

## Changes
- `TransactionKit/Sources/TransactionKit/SaverInterest.swift` (new) — what counts as interest, and matching it against a Saver's YNAB account.
- `TransactionKit/Sources/TransactionKit/YNABPayloadBuilder.swift` — `buildInterest`, which builds the entries for the Savers' own accounts. `build` is unchanged.
- `TransactionKit/Tests/TransactionKitTests/SaverInterestTests.swift` (new) — engine and builder tests.
- `SPEC.md` — section 12 and a sentence in section 3. The six passes are untouched.
- `YNAB Reconciler/SaverInterestRows.swift` (new) — what was read, what it means, and the one combined row.
- `YNAB Reconciler/SaverInterestView.swift` (new) — the list of payments, each with its category.
- `YNAB Reconciler/ReconcileViewModel.swift` — the setting, the extra reads, the suggested categories, the single tick, the review, the check before sending, and unclear sends by account.
- `YNAB Reconciler/SaverLinks.swift` — the linked Savers whose interest can be read.
- `YNAB Reconciler/ReconcileView.swift` — the interest row and the question card. The card, the round button and the row label are now shared with the existing ones.
- `YNAB Reconciler/AdvancedSettingsView.swift` — the "Enter Saver interest" toggle.
- `YNAB Reconciler/FakeSharedAccount.swift`, `ContentView.swift` — the three launch arguments; the fake YNAB now keeps entries by account.
- `YNAB ReconcilerTests/SaverInterestAppTests.swift` (new) — app tests. `SharedAccountTests.swift` — the existing unclear-send tests now name the account; what they expect is the same.
- `docs/privacy.md`, `docs/support.md`, `ARCHITECTURE.md`, `API.md`, `PRODUCT.md`, `plans/README.md` — as the plan says.

## Deviations from the plan
- Criterion 3 writes "+$6.20" and "+$14.35" under "Savers in YNAB". The app shows "$6.20" and "$14.35", because that card already shows money in without a plus sign. I kept its format.

Decisions where the plan left room:
- Only linked Savers that Up lists with the same ownership as the selected account are read. An old link to a closed Saver would otherwise fail every check.
- If a payment's chosen category no longer exists, the payment needs a category again and all interest is unticked.
- Only the latest past interest entry decides the category. If its category can't be used, the next rule applies.
- One Saver with several payments in different categories shows the category names as a list.

## Verification
- Build: succeeded on iPhone 18 Pro. Warnings in changed files: none in the final build. An earlier build log had one in `SharedAccountTests.swift:682` (a redundant `#require`), on a line this plan didn't change.
- Release build: succeeded.
- Core tests: 101 passed, 0 failed (72 and 29).
- App tests, whole unit plan on the finished code: 262 passed, 0 failed. Added: `SaverInterestAppTests`, and `SaverInterestTests` in the core package.
- Simulator checks (iPhone 18 Pro):
  1. `-FixtureSaverInterest` main screen — pass
  2. The list, and changing a category without ticking the row — pass
  3. Review, alone and with Greengrocer — pass, except for the plus sign above
  4. After Send, the Savers match and the row is gone — pass
  5. `-FixtureSendUnclear` — pass: recognised as arrived, and the row is gone
  6. `-FixtureInterestProblems` — pass
  7. `-FixtureInterestQuestion`, both answers — pass
  8. Other launches — pass: `-FixtureData`, shared account alone, and with Saver links, covered purchase and twin purchases show what they should, without the card or interest. I compared them with the code and the fixtures, not with screenshots from before.
- After these checks I only marked one Debug enum `nonisolated` and changed test code, to remove concurrency warnings. All tests and the Release build were run again after that; the simulator checks weren't.
- Screenshots: [main screen](034-saver-interest/01-main-screen.png), [Saver interest](034-saver-interest/02-saver-interest.png), [review](034-saver-interest/03-review.png), [problems](034-saver-interest/04-problems.png), [correction](034-saver-interest/05-correction.png), [question](034-saver-interest/06-question.png), [Advanced](034-saver-interest/07-advanced.png)
- Accessibility: every new control has a label. At the largest text size the main screen, card, list, review and correction hold; the "Saver interest" title is cut to "Saver intere…". In Dark Mode I looked at the main screen with the card, the review, the correction and Advanced. Not looked at: the list in Dark Mode, and the new toggle itself at the largest text size (the screenshot stopped just above it).
- Strings: the app has no String Catalog yet; new text is in the code, like the rest.

## To check on the phone
1. Turn on "Enter Saver interest" when the card asks.
2. Interest entered by hand for January isn't offered again.
3. Interest left out on purpose for one Saver is offered, with the right category, and sending it makes that Saver match.

## Open questions
None.

## Suggestions
- `docs/privacy.md` says "Last updated: 1 January 2027". Change it if the merge is on another day.
