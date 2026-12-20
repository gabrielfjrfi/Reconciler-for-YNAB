# Response to 016-closest-date-wins-in-pass-1

## Status
Done. 1a and 1s are now one claiming stage ranked by date gap. All engine and app tests pass, and the debug and release builds succeed.

## Changes
- `TransactionKit/Sources/TransactionKit/Reconciliation.swift`:
  - Pass 1 now runs 1a+1s (new `matchNamedDirectAndSplits`), then 1h, then 1b.
  - Candidate generation moved out of `matchDirect` / `matchExistingSplits` into `directCandidates` / `existingSplitCandidates` (same code, same sort) so both stages can share it.
  - `DirectCandidate.match` and `ExistingCandidate.split` build the outputs.
  - 1a claims stay `DirectMatch`es and still feed `matchedPairs` for 4f/4r. 1s claims stay `ExistingSplit`s.
- `TransactionKit/Tests/TransactionKitTests/EngineRulesTests.swift`: added the three tests from the plan, using invented names and ids:
  - `closestDateWinsOverKind` (the regression case)
  - `pairWinsAtEqualGap`
  - `closerPairBeatsFartherTriple`
- `SPEC.md`:
  - §3 table: rows 1a and 1s merged into `1a/1s` ("Direct match or shared cost, names agree; closest date first"), placed before 1h.
  - §3 Pass 1: the staging is now the 1a/1s → 1h → 1b order with the three ranking keys.
  - The Pass 1s note now says it is claimed together with 1a.
  - §8: new trap "Closest date before kind", in anonymised form.

## Deviations from the plan
None.

## Verification
- Build: succeeded (Debug, `YNAB Reconciler` scheme, iPhone 18 Pro (iOS 27.2) simulator). Warnings in changed files: none.
- Release build: succeeded (iPhone 18 Pro, iOS 27.2 simulator). The only warning was the generic `appintentsmetadataprocessor` "Metadata extraction skipped" note, which is not in a changed file.
- Engine tests: `swift test --package-path TransactionKit` ran 50 tests (29 in 3 suites + 21 Networking): 50 passed, 0 failed.
  - The golden fixture tests pass, and `Fixtures/` and `*expected.json` were not touched.
  - Regression check: I put back the old `Reconciliation.swift` temporarily and ran the tests. `closestDateWinsOverKind` failed (no split found for the first YNAB row). With the new code it passes.
- App tests: `YNAB ReconcilerTests` ran 90 tests: 90 passed, 0 failed. No app tests were added (engine-only plan). The working tree also holds the uncommitted plan 014 changes, which I left alone, so this run included them.
- Simulator checks: not needed; the plan is engine-only (acceptance criterion 4). The 1a+1s ranking as implemented:
  - `Reconciliation.swift:243`: pass 1 calls `matchNamedDirectAndSplits` first, then `matchHeldAmounts` (1h, line 253), then `matchDirect(requireAlikeNames: false)` (1b).
  - `Reconciliation.swift:515` `matchNamedDirectAndSplits`: builds 1a candidates with `directCandidates(requireAlikeNames: true)` and 1s candidates with `existingSplitCandidates(requireAlikeNames: true)` from the same pool. It then claims them greedily, one-to-one across all Up and YNAB ids.
  - The sort at `Reconciliation.swift:546–550` ranks by:
    1. date gap (1a `|up.date − ynab.date|`, 1s `|purchase.date − ynab.date|`)
    2. `kindOrder` (pair 0 before triple 1)
    3. `rank`, the candidate's position in its own pre-sorted list. That list uses each kind's existing tie-breaks: 1a by Up date, Up id (`directCandidates` sort at line 495); 1s by evenness, YNAB id, purchase id, deposit id (`existingSplitCandidates` sort at line 755).

## Open questions
None.

## Suggestions
- In SPEC §3, the paragraphs on one-to-one matching and the greedy ranking (gap, Up date, Up id) sit under the "Pass 1s" heading, though they describe pass 1 direct matching. Moving them under "Pass 1" would read better. I didn't change it because it is outside this plan's scope.
