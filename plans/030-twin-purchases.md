# 030 — Two purchases of the same amount on the same day

## Goal
After sending one of two equal purchases, the app knows which one it sent. The
other one stays in the list, to enter with its own category, and an unclear
answer from YNAB can't lead to the same purchase being sent twice.

## Why
An entry in YNAB doesn't say which Up transaction it came from. When two have
the same amount and day, pass 1 picks by Up id, which is chance.

Proven on the engine on 2026-12-29, sending `m-sent` (Cafe, -$5.00) while an
equal purchase of the same day is still to enter:

| The other purchase | Its Up id | Entry is matched to | Still to enter |
|---|---|---|---|
| Same shop | sorts first | the other one (wrong) | `m-sent` (wrong) |
| Same shop | sorts last | `m-sent` | the other one |
| Another shop | either | `m-sent` | the other one |
| Another shop, and the payee sent was renamed | sorts first | the other one (wrong) | `m-sent` (wrong) |
| The day before | either | `m-sent` | the other one |

What the person sees in the wrong cases:
- **After a clear success.** The purchase sent is logged, so it stays under
  "Sent" and can't be sent again. The other one disappears from the list as
  matched, although nobody entered it. YNAB stays one purchase short.
- **After an unclear answer.** The app says that YNAB doesn't show it yet, and
  the next Send creates it again. The two entries then match both purchases, so
  the balance is right, but the second entry has the first one's payee and
  category.

With only the tie-break in section 1 applied, every wrong row above comes out
right and all the engine's tests, golden fixtures included, still pass.

## Scope
The engine, `SPEC.md`, the app and their tests.

### 1. `TransactionKit/Sources/TransactionKit/Reconciliation.swift`
- `ReconciliationParameters.sentIDs: Set<String> = []`: Up transactions known to
  have been entered in YNAB by the app.
- In pass 1t and in the pairs of pass 1 (`directCandidates`: 1a, 1p, 1b), a
  transaction in `sentIDs` goes first at the same date gap: gap, **sent**, Up
  date, Up id. It never makes or rejects a pair and doesn't change the order of
  the stages.
- Passes 1h, 1s and 3 to 6 don't change.

### 2. `SPEC.md`
Passes 1t and 1, the inputs in §2, and a new trap in §8 with the example above
(made-up data).

### 3. `YNAB Reconciler/ReconcileViewModel.swift`, matching
`reconciliationParameters` passes the pushed log's ids as `sentIDs`. A refresh
uses the same parameters. No new stored data.

### 4. `ReconcileViewModel.swift`, after an unclear answer
Matching can't tell whether a new entry is the one just sent, so compare with
what was there before:
- The check before sending already reads YNAB. Keep the ids it returned, with
  the request, as the **unresolved send**, in memory only.
- After an unclear answer, an entry sent has **arrived** when YNAB holds an entry
  whose id wasn't there before, with the same date and amount and the same
  category, or the same transfer account for a transfer. One to one. When
  several fit, an equal payee goes first, then the YNAB id.
- What has arrived is logged as sent straight away, also when only some did.
  The log is saved before the results are installed.
- Later attempts compare with the ids from **before the first attempt**. The
  check before the next Send looks for late arrivals first, logs them, and takes
  them out of the review as "already in YNAB". Only then does it go on.
- A successful refresh does the same, so closing the review loses nothing.
- The unresolved send is forgotten when everything in it has arrived, when the
  plan or account changes, or when a later send has a clear success or is
  refused by YNAB.
- After a clear success, "arrived" stays as in plan 029 (matched in the new
  results), now with the sent ids in the log.

The messages and the table of plan 029 stay the same.

### 5. Debug data
`-FixtureTwinPurchases`, with `-FixtureSharedAccount -FixtureSaverLinks`: only
two purchases "Corner Cafe" of -$5.00 on the same day, with ids so that the
second one in the list sorts first, both with a suggested category, and an
everyday difference of -$10.00. Every linked Saver matches and Car is "Not in
YNAB". Face ID is skipped. It works with `-FixtureSendUnclear`. Add it to the
list in `plans/README.md`.

### 6. Docs
- `ARCHITECTURE.md`, "Duplicate protection".
- `ROADMAP.md`: remove the idea about two purchases of the same amount.

## Must not change
- The golden fixtures. With no `sentIDs`, the results are exactly today's.
- The pushed log's format, the JSON of a request, the check before sending, and
  never repeating a create by itself.
- What a screen looks like.

## Not covered
- The app is closed between an unclear answer and the next refresh: the
  unresolved send is lost, as today.
- The payee sent was renamed to look like the *other* purchase's shop: names are
  tried before the tie-break.
- Two equal shared costs on the same day, with Shared account off.

## Acceptance criteria
With `-FixtureSharedAccount -FixtureSaverLinks -FixtureTwinPurchases`:
1. "2 to sort", two rows "Corner Cafe" of -$5.00. Tick only the one whose id sorts
   last and send: the main screen says "1 to sort", the other purchase is still
   under "Enter in YNAB", nothing is under "Sent", and Difference is -$5.00.
2. Tick and send the other one: "Reconciled".
3. With `-FixtureSendUnclear` as well, criteria 1 and 2 give the same result,
   without a warning, and YNAB holds two entries, not three.

## Tests
- `EngineRulesTests`: every row of the table in "Why", with and without
  `sentIDs`; the same for two equal transfers to one Saver (pass 1t); a sent
  purchase two days away doesn't beat an equal one of the same day.
- Golden fixtures unchanged.
- `SendCheckTests`, each with two equal purchases where the unsent one sorts
  first:
  - clear success: the sent one is matched, the other one is still to enter;
  - unclear, arrived: counts as sent, one POST;
  - unclear, not there until after the second read: the next Send finds it and
    doesn't POST again;
  - the same, but the review is closed and the person refreshes: it is logged;
  - unclear, and an equal entry was in YNAB before: that one never counts as
    arrived;
  - three sent, one arrived: only that one is logged, the review keeps two.
- A log from the previous version loads and is used as `sentIDs`.

Not a milestone's last plan.
