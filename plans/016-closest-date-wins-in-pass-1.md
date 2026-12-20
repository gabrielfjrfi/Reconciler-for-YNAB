# 016 — Closest date wins between pass 1a and pass 1s

## Goal

In pass 1, a direct match whose names agree (1a) no longer beats a shared
cost whose names agree (1s) that sits closer in date. Stages 1a and 1s
become one claiming stage ranked by date gap.

## Why

Seen on real data, 2026-12-20 (details kept out of the repo). Two bills
from the same café, a week apart, each split with a partner:

| Up | | YNAB |
|---|---|---|
| 12 Dec purchase −25.00, 12 Dec repayment +12.50 | → | 12 Dec −12.50 |
| 19 Dec purchase −50.00, 21 Dec repayment +25.00 | → | 19 Dec −25.00 (just sent by the app) |

Correct result: two 1s triples, each with a 0-day gap. Actual result:
1a runs first and pairs the 12 Dec −25.00 purchase with the 19 Dec −25.00
YNAB row (names agree, same amount, 7 days apart, within `tolerance`).
That pushes everything else downstream into wrong answers:

- the 12 Dec −12.50 YNAB row is left with no counterpart → "Check these
  yourself" (it is correct, it should not be deleted);
- pass 4f then pairs the 12 Dec repayment with the stolen 1a match → "Correct
  the amount" asks to change the 19 Dec row from −25.00 to −12.50 (wrong);
- the 19 Dec bill and its repayment go back to pass 4 as a shortlist.

Same-direction, same-merchant, same-amount bills a week apart are common
(weekly café, groceries), so 1a's 7-day window is too eager when a closer
explanation exists in 1s. The fix is ordering, as SPEC §8 already does for
other traps.

## Scope

### 1. `TransactionKit/Sources/TransactionKit/Reconciliation.swift`

Replace the first three stages of pass 1 (1a, then 1h, then 1s) with:

1. **1a+1s, one claiming stage.** Generate every 1a candidate (as
   `matchDirect` with `requireAlikeNames: true`) and every 1s candidate (as
   `matchExistingSplits` with `requireAlikeNames: true`) from the same pool.
   Claim them together, greedily, one-to-one across all Up and YNAB ids, in
   order of:
   1. ascending date gap (1a: `|up.date − ynab.date|`; 1s:
      `|purchase.date − ynab.date|`)
   2. pairs (1a) before triples (1s) at equal gap
   3. then each kind's existing tie-breaks (1a: Up date, Up id; 1s:
      evenness, YNAB id, purchase id, deposit id).
2. **1h**, unchanged, on what is left.
3. **1b**, unchanged.

Outputs stay where they are today: 1a claims are `DirectMatch`es (they keep
feeding `matchedPairs` for passes 4f and 4r), 1s claims are `ExistingSplit`s.
Refactor `matchDirect` / `matchExistingSplits` only as far as needed to share
candidate generation; their behaviour when called for 1b and pass 3 must not
change.

Note the order change: 1h used to run between 1a and 1s; it now runs after
both. A 1s triple and a 1h correction can only compete for the same YNAB row
when that row equals both a held amount and purchase + repayment, which is
very rare; accept it.

### 2. `SPEC.md`

- §3 table: rows 1a and 1s become one row `1a/1s` ("Direct match or shared
  cost, names agree; closest date first") before 1h.
- §3 Pass 1: replace the staging description with the order above and the
  three ranking keys.
- §8: add a trap **"Closest date before kind"** with the case above in
  anonymised form (two same-merchant bills a week apart, both split).

### 3. Tests — `TransactionKit/Tests/TransactionKitTests/EngineRulesTests.swift`

Add, with invented names and ids (no real data):

- **Regression:** Up: `SQ *CAFE EXAMPLE` −25.00 on day 0, partner +12.50 on
  day 0, `SQ *CAFE EXAMPLE` −50.00 on day 7, partner +25.00 on day 9. YNAB:
  `Cafe Example` −12.50 on day 0, `Cafe Example` −25.00 on day 7. Expect two
  `splitsInYNAB` (each pairing as described), no `matched`, no `amends`, no
  `queries`, no `shareBlocks`, identity holds.
- **Pair wins at equal gap:** an Up −20.00 and a YNAB −20.00 on the same day
  with agreeing names, plus an Up −40.00 + partner +20.00 the same day that
  could also explain that YNAB row as a 1s triple. Expect the 1a match, and
  the −40.00/+20.00 left for later passes.
- **Closer 1a still beats farther 1s:** 1a candidate 1 day apart, 1s
  candidate 3 days apart for the same YNAB row → 1a wins.

## Must not change

- `Fixtures/` and every `*expected.json`. The golden tests must pass
  unchanged (the anonymised fixtures never have agreeing names, so 1a and 1s
  find nothing there).
- Passes 1b, 2–6 and their parameters; the app target; the report script
  output format.

## Acceptance criteria

1. `swift test --package-path TransactionKit`: all pass, including the
   golden tests and the three new ones.
2. App tests pass unchanged.
3. Debug and Release builds succeed; list warnings in changed files.
4. No simulator screenshots needed (engine-only). Instead, state in the
   response the 1a+1s ranking as implemented, with file and line.

After it is implemented, the owner will re-run `scripts/report.sh --since
2026-12-01` to confirm the real case reconciles cleanly.
