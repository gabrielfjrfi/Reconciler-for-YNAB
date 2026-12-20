# 014 — Review token: demo Up data for App Review, and build 4

## Goal

An App Store reviewer can run the full real flow (setup, real YNAB sign-in,
refresh, review, send to YNAB) without a real Up account. Typing a fixed,
publicly documented review token into the normal Up token field makes the app
use built-in demo Up data instead of calling Up. Everything on the YNAB side
stays real.

## Why

Apple rejected 1.0 (3) under guideline 2.1 and asked for "an UP API token to
access all contents in the app". A real Up token would expose the owner's bank
data, including joint accounts, and Up's terms say tokens are for personal use
only. Sample mode is fully offline and Apple did not accept it as access to
"all contents". The owner will give Apple a separate YNAB trial account plus
this review token.

## Scope

### 1. New file `YNAB Reconciler/ReviewUpClient.swift`

- `enum ReviewDemo` with
  `static let upToken = "reconciler-app-review-demo"` and
  `static func isReviewToken(_ token: String) -> Bool` (compares after
  trimming whitespace and newlines, case-sensitive). This value is public and
  not a secret; it only switches on demo data.
- `struct ReviewUpClient: UpClientProtocol` that never touches the network:
  - `ping()` succeeds.
  - `fetchAccounts()` returns one account: id `review-spending`, display name
    `Spending`, type `TRANSACTIONAL`, balance equal to `fetchBalanceCents`.
  - `fetchBalanceCents(accountID:)` returns a fixed balance, 1,234.56 AUD
    (123456 cents), for any account ID including nil.
  - `fetchTransactions(since:timeZone:accountID:progress:)` returns the demo
    transactions below with dates on or after `since`, calls `progress` once
    (1 page, N transactions) if given, and ignores `accountID`.
- Demo transactions, all `SETTLED`, AUD, generated relative to today in the
  given time zone. Each date is `max(today - offset, since)` so every row falls
  inside the reconcile window even on the 1st of the month. Description,
  amount, day offset:
  1. Harvest Grocer, -64.20, 0
  2. City Transit, -4.50, 1
  3. Corner Cafe, -6.80, 1
  4. Parkside Bakery, -12.00, 2
  5. Northside Hardware, -38.95, 3
  6. Pixel Electronics, -129.00, 4
  7. Noodle House, -27.40, 5
  8. Salary, +2,500.00, 6 (transaction type a normal credit, not a transfer)
- IDs are stable per row (for example `review-up-1` ... `review-up-8`) so the
  pushed log recognises rows already sent to YNAB on a later refresh.
  `createdAt` is a valid RFC 3339 timestamp for the row's date at 12:00 local
  time. Build the values with the existing `UpTransaction` initialiser or
  decoder; do not change `TransactionKit/`.

### 2. `YNAB Reconciler/ReconcileViewModel.swift`

- The default `makeUpClient` returns `ReviewUpClient()` when
  `ReviewDemo.isReviewToken(token)`, else `UpClient` as today. This covers the
  setup token check (`ping`) and the account pickers.
- `performRefresh` uses `ReviewUpClient()` instead of `UpClient` when
  `ReviewDemo.isReviewToken(upToken)`. The YNAB client, cache use for YNAB,
  matching, review and sending are unchanged.
- Add `var isUsingReviewDemo: Bool { ReviewDemo.isReviewToken(upToken) }`.
- The review token is saved in the Keychain like any token.

### 3. Visible label — `YNAB Reconciler/ReconcileView.swift`

When `model.isUsingReviewDemo` and not sample mode, show a small label above
the results and on the Ready card: "Demo Up data (review token)". Use the same
style as the existing "Sample data" label, without its Exit button.

### 4. Build number — `YNAB Reconciler.xcodeproj/project.pbxproj`

Dropped at review (2026-12-21): build numbers now come from
`scripts/testflight.sh`, so `CURRENT_PROJECT_VERSION` stays as committed.
Original text: `CURRENT_PROJECT_VERSION` from `3` to `4` in all four configurations.
`MARKETING_VERSION` stays `1.0`.

### 5. Tests — `YNAB ReconcilerTests/`

- `ReviewDemo.isReviewToken` true for the token, the token with surrounding
  spaces or a newline; false for empty, a different case, and a real-looking
  token `up:yeah:abc`.
- `ReviewUpClient.fetchTransactions` with `since` = first of the current month
  returns 8 rows, none dated before `since` or after today, with stable IDs
  across two calls.
- With `since` = today, all 8 rows are dated today.
- A view model given the review token via `verifyAndSaveUpToken` succeeds with
  a transport that fails every request (proves no Up network call), and
  `isUsingReviewDemo` is true.

## Must not change

- `TransactionKit/` (sources, tests, fixtures), `Fixtures/`, `SPEC.md`.
- Sample mode, YNAB sign-in, the relay, sending and the pushed log.
- Behaviour for any token that is not the review token.
- Bundle ID, signing, display name, OAuth settings.

## Acceptance criteria

1. Setup with the review token passes the Up step without network access and
   offers the account "Spending".
2. With `-FixtureData`-style fake YNAB data, or an equivalent test, a refresh
   with the review token shows the 8 demo rows; the label "Demo Up data
   (review token)" is visible.
3. Any other token still uses the real Up client (test or code reference).
4. ~~Settings > About shows Version "1.0 (4)".~~ Dropped with Scope 4.
5. All engine and app tests pass; golden fixtures untouched.

## Tests

As in Scope 5, plus simulator screenshots for criteria 1, 2 and 4. Do not sign
in to the real YNAB in the simulator; use the existing fake authenticator and
fake YNAB data where needed, and say which.
