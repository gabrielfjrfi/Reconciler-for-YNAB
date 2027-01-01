# Response to 036c-smaller-sent-chip

## Status
Done. All 5 acceptance criteria pass.

## Changes
- `YNAB Reconciler/AmountChip.swift` — `isLarge` removed; every chip is `.callout` medium with padding 9 and 2. The preview shows one chip per state.
- `YNAB Reconciler/SendResult.swift` — the card after a send uses that chip.

## Deviations from the plan
None.

## Verification
- Build: succeeded on iPhone 18 Pro. Warnings in changed files: none.
- Release build: succeeded, on the finished code (`0752fb7`).
- Core tests: not run; `TransactionKit/` isn't touched and the plan says they needn't.
- App tests, whole unit plan on the finished code (`0752fb7`): 281 passed, 0 failed. None added: only the look changed.
- Simulator checks (iPhone 18 Pro, `-FixtureSharedAccount -FixtureSaverLinks -FixtureSaverInterest`):
  1. Greengrocer sent as Groceries: "1 sent", the name, $265.80 in a green chip the size of the category card's, green bar — pass
  2. Three categories sent together: names and chips line up on their text, and the bar under Groceries keeps its place. The other two have no bar, as before, because interest raised their amounts — pass
  3. Largest accessibility text size in Dark Mode: nothing is cut, and the last row scrolls clear of Done — pass
  4. The category card looks the same as in plan 036's screenshot — pass
  5. The whole unit plan and the Release build pass — pass
- Screenshots: [card after a send](036c-smaller-sent-chip/01-sent-card.png)
- Accessibility: the card after a send was checked at the largest text size in Dark Mode. The category card was checked at the normal size only, since its chip is unchanged. Missing labels or layout problems: none. The label is still "Groceries, $265.80 left to spend, was $350.00".
- Strings: no new ones.

## To check on the phone
1. After a real send, the amount is the same size as in the category card.

## Open questions
None.

## Suggestions
None.
