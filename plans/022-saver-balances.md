# 022 — Compare Saver balances

## Goal
A "Savers" section on the Reconcile screen shows each Saver's balance in Up
beside its YNAB account, with a tick or the difference. If the gap is only a
transfer that hasn't been sent yet, it says so.

## Why
Interest is paid into the Savers, so comparing only the everyday account
never shows it. This is step 1, comparing. Explaining a difference and
entering interest is a later plan, written once a real interest payment has
been seen in Up's data. Decided for that plan (2026-12-27): interest goes to
the Saver's own category, not Ready to Assign.

Mockup: screen 9. Screen 10 is the later step and is not part of this plan.

## Prerequisites
Plan 020 built first. This plan makes no new requests: it uses the Up and YNAB
account lists the refresh already fetches.

## Scope
No engine change. The section never affects the balance identity, the totals
or what can be sent.

### 1. `YNAB Reconciler/SaverBalances.swift` (new)
A pure function from the two account lists, the links and the current rows to
`[SaverBalance]`:
- One entry per linked YNAB account. Savers that share one are added together
  and their names joined with " + ".
- One entry per unlinked Saver, with no balances.
- "Not in YNAB" Savers are left out.
- `difference = Up − YNAB`.
- `waiting = −(sum of balanceEffectCents)` of this account's transfer rows in
  "Enter in YNAB" or "Sent". A $300.00 move to the Saver is -$300.00 on the
  everyday account, so it explains +$300.00 here.

| Condition, in order | Status |
|---|---|
| unlinked | "Link Saver" |
| `difference == 0` | "Matches", with a tick |
| `difference == waiting`, some rows not sent | "Matches after N transfer(s)" |
| `difference == waiting`, all rows sent | "Matches after the next refresh" |
| otherwise, `rest = difference − waiting` | "$X more in Up" when `rest > 0`, "$X more in YNAB" when `rest < 0` |

Check `difference == 0` first: balances and rows can briefly disagree, and
equal balances need no action.

### 2. `YNAB Reconciler/ReconcileViewModel.swift`
`saverBalances`, computed from stored state. Empty for "All accounts", in
sample mode, before a refresh, and when there are no Savers to show.

### 3. `YNAB Reconciler/ReconcileView.swift`
Section "Savers" with its count, after the action groups and above "Sent to
YNAB". Each row: the Saver's name and the status, then "Up $…" and "YNAB $…".
- Matches: green with a tick. Waiting: accent colour with the transfer icon.
  A difference or a missing link: orange. The words carry the meaning, never
  colour alone.
- Order: differences, unlinked, waiting, matching; by name within each.
- An unlinked row opens Saver links. Other rows aren't tappable.
- Footer: "Balances now, in Up and in YNAB."
- At accessibility sizes the status and balances stack. Each row is one
  VoiceOver element.

### 4. Debug data
`-FixtureSharedAccount` balances, Up then YNAB: Holiday 2,300.00 / 2,000.00;
Rainy day 4,862.40 / 5,000.00; Home 18,250.00 / 18,250.00; Car 900.00.

### 5. Docs
`ARCHITECTURE.md`: the section, and that it is separate from the engine.

## Must not change
The engine, the top balance card, "No gap between UP and YNAB." and the
confetti, which are about the everyday account only.

## Acceptance criteria
With `-FixtureSharedAccount -FixtureSaverLinks`:
1. Home says "Matches".
2. Holiday says "Matches after 1 transfer".
3. Rainy day says "$12.40 more in Up": its $150.00 move out is taken into
   account first (4,862.40 − 5,000.00 = −137.60, and −137.60 + 150.00 =
   12.40).
4. Car says "Link Saver" and opens Saver links. Gifts isn't listed.
5. `-FixtureData` has no Savers section.

## Tests
App (`SaverBalanceTests`): every status row; both directions of a move; two
Savers sharing one account; a sent row still explains the gap; "Not in YNAB"
left out; "All accounts" gives nothing.

## To check on the phone
Each Saver's two balances match what Up and YNAB show. If round-ups go to a
Saver, look at that one: Up reports a round-up on the purchase, and the app
doesn't read it yet.
