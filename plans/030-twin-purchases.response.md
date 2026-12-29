# Response to 030-twin-purchases

## Status
Done — all three acceptance criteria pass in the simulator, and the engine tests and the app suites it touches pass.

## Changes
- `TransactionKit/Sources/TransactionKit/Reconciliation.swift` — `ReconciliationParameters.sentIDs`; at the same date gap a sent transaction goes first in passes 1t, 1a, 1p and 1b.
- `TransactionKit/Tests/TransactionKitTests/EngineRulesTests.swift` — every row of the plan's table with and without `sentIDs`, two equal transfers, two equal payments to a partner, and a sent purchase two days away.
- `SPEC.md` — `sentIDs` in §2, passes 1t and 1, the new trap in §8 and the parameter table in §10.
- `YNAB Reconciler/ReconcileViewModel.swift` — the pushed log's ids go to the engine as `sentIDs`; `UnresolvedSend` keeps an unclear send and what YNAB held before it; arrivals are logged after an unclear answer, at the check before the next Send, and at a refresh.
- `YNAB Reconciler/FakeSharedAccount.swift`, `ContentView.swift` — `-FixtureTwinPurchases`.
- `YNAB ReconcilerTests/SharedAccountTests.swift` — the plan's `SendCheckTests`, and `UnresolvedSendTests`. The fake YNAB now returns the category of what it saved and can answer a refresh.
- `ARCHITECTURE.md`, `ROADMAP.md`, `plans/README.md` — as in sections 5 and 6.

## Deviations from the plan
None in what it asks for. Points it left open, and what I chose:
- **"Refused by YNAB"** is taken literally. If the next Send never reached YNAB (no connection), the unresolved send is kept, because nothing new is known about it.
- **What YNAB held before is kept per entry**, not once per send. An entry that has arrived is also added to the "before" ids of the ones still missing, so with three equal purchases one arrival can't be counted twice.
- **A row that was logged as arrived** always reads "Already in YNAB" in the review, even if matching gave the entry to another purchase.
- **If the log can't be saved during a refresh**, the main screen shows the existing "duplicate protection could not be saved" message.
- **One existing test changed**: in `uncertainResultsNeverSayNothingWasSent`, when only some entries arrived the log now holds that one instead of being empty, as section 4 asks.

## Verification
- Build: succeeded on iPhone 18 Pro. Warnings in changed files: one in `SharedAccountTests.swift` about a redundant `#require`, on a line that was there before.
- Release build: succeeded, no warnings in the app's code.
- Engine tests: 84 passed, 0 failed (58 + 26). Golden fixtures untouched.
- App tests: 108 passed, 0 failed, in the 9 suites run: SendCheck, UnresolvedSend, CoveredPurchase, SharedAccount, SaverLinks, ReadyToAssign, SaverBalance, SuggestedCategory, YNABSignIn. Not the whole unit plan, since this isn't a milestone's last plan.
- Simulator checks (iPhone 18 Pro, iOS 27.3):
  1. "2 to sort"; ticking and sending the first row, whose id sorts last, gives "1 to sort", Difference -$5.00, the other one still under "Enter in YNAB" and no "Sent" — pass — [before](030-twin-purchases/01a-two-to-sort.png), [after](030-twin-purchases/01b-one-sent-one-to-sort.png)
  2. Sending the other one gives "Reconciled" — pass — [screenshot](030-twin-purchases/02-both-sent-reconciled.png)
  3. The same with `-FixtureSendUnclear`, without a warning — pass — [first](030-twin-purchases/03a-unclear-one-to-sort.png), [second](030-twin-purchases/03b-unclear-both-sent-reconciled.png). Two entries, not three: YNAB went from $2,950.55 to $2,940.55.
- The two rows look the same, so the screenshots can't show which one was sent. `aClearSuccessLeavesTheOtherEqualPurchaseToEnter` checks it by id with the same data.
- Accessibility: no screen changes, so no largest-text or Dark Mode screenshots, as instructed. No new controls.
- Strings: no new user-facing strings.
- Xcode's MCP tools could not be loaded in this session, so I built with `scripts/test.sh build` and `xcodebuild`.
- Two builds first failed on a stale `TransactionKit.swiftmodule` in Xcode's DerivedData, generated at 19:56 today, before this plan. I moved it and `TransactionKit.o` out of DerivedData into this session's temporary folder, and the build then passed. Both are generated files.

## To check on the phone
1. The next time there are two equal purchases on one day: send one, and the other should stay in the list.

## Open questions
None.

## Suggestions
- If someone deletes a sent entry in YNAB and enters its twin by hand, that entry is now matched to the one that was sent, and the twin shows as still to enter. Clearing the pushed log undoes it.
