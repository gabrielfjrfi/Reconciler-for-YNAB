# 014 — Response (written at review, 2026-12-21)

The Xcode agent implemented this plan without writing a response file. This
note records the review of that work instead.

## Done
- `ReviewUpClient.swift`: `ReviewDemo.upToken` / `isReviewToken` (trimmed,
  case-sensitive) and an offline `ReviewUpClient` with the "Spending" account,
  balance 1,234.56 and the 8 demo rows, dated `max(today - offset, since)` at
  12:00 local, IDs `review-up-1`...`review-up-8`, built through the
  `UpTransaction` decoder. Salary is a "Deposit", not a transfer.
- `ReconcileViewModel`: default `makeUpClient` and `performRefresh` use the
  review client for the review token; YNAB client and cache unchanged;
  `isUsingReviewDemo` added.
- `ReconcileView`: "Demo Up data (review token)" label above results and the
  Ready card, sample-data style, no Exit button; sample mode wins.
- `FakeSetupData`: the review token behaves as in a real launch under
  `-FixtureData`.
- Tests (`ReviewDemoTests`): token recognition, row dates and stable IDs,
  all-today case with progress, account and balance, setup with a failing
  transport, other tokens still hit Up, refresh shows the 8 rows with only
  api.ynab.com requested.
- Screenshots 01-04, 06 in `plans/014-review-token-demo-up-data/` (fake
  setup authenticator and fake YNAB data).

## Changed at review
- Scope 4 (build number bump) dropped: build numbers come from
  `scripts/testflight.sh`. Screenshot 05 (About "1.0 (4)") removed with it.

## Not changed
`TransactionKit/`, `Fixtures/`, `SPEC.md`, sample mode, sign-in, relay,
sending, pushed log, bundle ID and signing.

## Engine view
The demo rows enter as ordinary settled Up rows. No two share a merchant
(pass 2) and none is from a partner (passes 3-5), so against an empty YNAB
plan nothing pairs in any pass and all 8 are left over as genuine gaps
("Add" rows), as the refresh test checks.
