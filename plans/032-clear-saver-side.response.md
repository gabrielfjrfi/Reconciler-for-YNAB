# Response to 032-clear-saver-side

## Status
Done — all seven acceptance criteria pass in the simulator, against the fake YNAB only. Nothing was sent to the real YNAB.

## Changes
- `TransactionKit/Sources/Networking/YNABClient.swift` — `createTransactions` returns `YNABCreateResult` (the ids, and each transfer with its other side); new `markCleared(planID:transactionIDs:)`, retried like a read.
- `TransactionKit/Sources/TransactionKit/Models.swift` — `YNABTransaction.transferTransactionID`, optional. Nothing in matching reads it.
- `YNAB Reconciler/ReconcileViewModel.swift` — the `clearSaverSide` setting (nil: not asked yet), the question, and clearing after a send. `UnresolvedSend.takeArrivals` also returns the Saver sides of what arrived.
- `YNAB Reconciler/ReviewSheet.swift` — the alert, and the note under the Savers.
- `YNAB Reconciler/AdvancedSettingsView.swift` — the switch under Sending.
- `YNAB Reconciler/ReconcileView.swift`, `RowDetailView.swift` — `SuggestedCategoryLabel`, one view for a suggestion in the list and in the picker.
- `YNAB Reconciler/FakeSharedAccount.swift`, `FakeSetupData.swift`, `ContentView.swift` — the fake's Saver sides, the PATCH and `-FixtureClearFails`.
- `docs/privacy.md` (the plan's text word for word, dated 29 December 2026), `docs/support.md`, `API.md`, `ARCHITECTURE.md`.
- Tests: `NetworkingTests`, `SharedAccountTests` (`SendCheckTests`), `SettingsTests`, `CoveredPurchaseTests`, `YNAB_ReconcilerTests`.

## Deviations from the plan
None in what it asks for. Points it left open, and what I chose:
- **A transfer that turns up late.** The check at the start of the next Send clears its Saver side, under the same conditions. A refresh doesn't (confirmed by the coordinator); see Known limits.
- **A Saver side YNAB doesn't name** in its answer counts as a failed clear, so the person is told. The app never guesses an id.
- **The alert's buttons use the primary colour.** With the app's accent they were hard to read on the system alert.
- **`-FixtureSharedAccount` stores its account ids**, as setup does. Before, the first Save in Settings looked like a change of plan and dropped the fake Saver links, so criterion 6 couldn't be checked.
- **Existing tests changed**: the send helpers in `SendCheckTests` and `CoveredPurchaseTests` start with the question answered "no", or their first Send would only ask; the plan 030 tests read `.upIDs` from the new result; three fake clients follow the protocol.

## Known limits
- If a transfer sent with an unclear answer is found only by a refresh, its Saver side stays uncleared, without a message. A refresh only reads.
- When YNAB keeps answering 5xx to the PATCH, the review stays on "Checking YNAB…" for about 15 more seconds, because it is retried like a read (1, 2, 4 and 8 s pauses).
- The message about a failed clear also shows in Settings, as every status message does. It goes at the next review or refresh.

## Verification
- Build: succeeded on iPhone 18 Pro. No warnings in the app's code; two older ones in tests (`#require` on `readyToAssign`, and the `init()` call in `YNAB_ReconcilerTests`).
- Release build: succeeded, no warnings in the app's code.
- Engine package: 87 passed, 0 failed (58 + 29, three of them new). Golden fixtures untouched.
- App tests: 161 passed, 0 failed, in the 14 suites run: SendCheck, Settings, SharedAccount, CoveredPurchase, CoveredSuggestion, CoveredCategory, SuggestedCategory, CategoryHabits, SaverLinks, SaverBalance, UnresolvedSend, YNABSignIn, GuidedSetup, SampleMode. Not the whole unit plan, since this isn't a milestone's last plan.
- A failed clear is unit-tested with 400, 401 and 404. The 5xx case is covered by the networking test (retry) and by criterion 4 in the simulator, not by an app test, which would wait for the real pauses.
- Simulator checks (iPhone 18 Pro, iOS 27.3):
  1. The first Send asks; "Mark as cleared" ends on "Reconciled" — pass — [question](032-clear-saver-side/01a-question.png), [after](032-clear-saver-side/01b-reconciled.png)
  2. "Leave uncleared" sends too — pass — [screenshot](032-clear-saver-side/02-leave-uncleared-reconciled.png). That no PATCH goes out is checked by `leavingThemUnclearedSendsNoPatch`; it can't be seen on screen.
  3. Advanced shows the switch on after "Mark as cleared", off before any answer, and it can be changed and saved — pass — [screenshot](032-clear-saver-side/03-advanced-switch-on.png)
  4. With `-FixtureClearFails`: "Reconciled", nothing left to sort, and the message — pass — [screenshot](032-clear-saver-side/04-clear-failed.png)
  5. With `-FixtureTwinPurchases`, sending one purchase doesn't ask — pass — [after](032-clear-saver-side/05-purchase-never-asks.png)
  6. Switch off: the note shows in the review of the covered purchase; switch on, or only a purchase: no note — pass — [screenshot](032-clear-saver-side/06a-review-uncleared-note.png)
  7. "Holiday trip" and "Transport" with the diamond, in lavender, under "Suggested"; both white under "Everyday" — pass — [normal](032-clear-saver-side/07a-picker-suggested.png), [largest text](032-clear-saver-side/07b-picker-largest-text.png). A chosen suggestion keeps its checkmark.
- Accessibility: at the largest text size the note goes to the end of the list with the Saver lines ([screenshot](032-clear-saver-side/06b-review-largest-text.png)); Dark Mode, [picker](032-clear-saver-side/07c-picker-dark-mode.png). VoiceOver labels read from the accessibility tree: "Suggested category: Holiday trip" under "Suggested", "Holiday trip" under "Everyday". The alert wasn't checked at the largest text size.
- Strings: new ones are in the code, since the app has no String Catalog yet.
- Built with `scripts/test.sh build` and `xcodebuild`, not Xcode's MCP tools.

## To check on the phone
1. The first real transfer sent with "Mark as cleared": both sides are cleared in YNAB, and nothing else changed.

## Open questions
None.

## Suggestions
- `plans/README.md` lists the launch arguments; `-FixtureClearFails` belongs there. I can't edit that file.
