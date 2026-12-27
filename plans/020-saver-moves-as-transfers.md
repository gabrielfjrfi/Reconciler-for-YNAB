# 020 — Saver moves as YNAB transfers

## Goal
A move between the reconciled Up account and a Saver is sent to YNAB as a
transfer, with no category. Each Saver is linked once to its YNAB account. A
move to a Saver nobody has linked yet can't be sent as spending by accident.

## Why
The app offered Saver moves under "Enter in YNAB" and required a category, so
they were sent as spending. They were also entered by hand as transfers, and
the YNAB account went far below its real balance.

Up names the other account in `relationships.transferAccount`, which the app
ignores. That alone is not enough: money arriving from a personal Up account
has one too, and for a joint plan it is income.

Mockups: screens 3, 4, 5 and 7.

## Prerequisites
Plan 019 built first, on the same branch (it adds `ownershipType`, `upAccounts` and
`-FixtureSharedAccount`).

## Rules
**Which moves are Saver moves.** Only when a specific Up account is selected.
For a transaction whose `transferAccount` is `c`:

| Condition, checked in order | Treated as |
|---|---|
| `c` is linked to a YNAB account | Transfer |
| `c` is marked "Not in YNAB" | Ordinary row, as today |
| `c` is in Up's account list, is a `SAVER`, and has the same `ownershipType` as the selected account | Unlinked Saver: can't be sent until linked |
| Anything else: a personal account, someone else's account, an account Up doesn't list | Ordinary row, as today |

The `ownershipType` test matters because one Up token can list both a
person's own accounts and the joint ones. Being in the list is not enough.

A link counts only while its YNAB account is open, on budget, has a
`transfer_payee_id` and isn't the account being reconciled. Otherwise the
Saver is unlinked again. Several Savers may share one YNAB account.

**Matching.** A linked move matches only a YNAB transfer to that same
account, and such a YNAB row matches only a linked move. If the move was
entered in YNAB as spending, the wrong entry shows under "Check these
yourself" and the transfer under "Enter in YNAB". That is intended: both need
attention.

## Scope

### 1. Engine: `Models.swift`, `Reconciliation.swift`
- `UpTransaction.transferAccountID: String?` from
  `relationships.transferAccount.data.id`.
- `ReconciliationParameters.transferLinks: [String: String]` (Up account ID
  to YNAB account ID), default empty.
- `AddAction.transferYNABAccountID: String?`, set for a linked move.
- New **pass 1t**, before 1a: pair a linked move with a YNAB row when the
  signed amounts are equal, `|date gap| ≤ tolerance`, and the row's
  `transferAccountID` is the linked account. Rank by gap, Up date, Up id,
  YNAB id; claim one-to-one. Output is a `DirectMatch`.
- After 1t, hold back the linked moves and the YNAB rows whose
  `transferAccountID` is any linked account. Passes 1a to 5 and 4r never see
  them.
- Pass 6 gets them back, but may pair a linked move only with a row for the
  same YNAB account, and an ordinary transaction only with an ordinary row.
- `ReconciliationParameters.unlinkedSavers: Set<String>`: moves to and from
  these Savers skip every pass that looks for a bill or a repayment. Added
  after testing: with Shared account off, the app paired two Saver moves as
  "Enter your half", which could be sent as spending.
- With `transferLinks` empty nothing is held back, so results are identical
  to today's.

### 2. Payload: `YNABPayloadBuilder.swift`
- `YNABCreateTransaction`: add `payeeID: String?` (`payee_id`); make
  `payeeName` and `categoryID` optional. Nil fields are omitted from the
  JSON, so existing requests encode byte for byte as before.
- `build` gains `transferPayeeIDs: [String: String]` (YNAB account ID to
  payee ID) and `unlinkedSaverUpIDs: Set<String>`, both default empty.
  - An add with `transferYNABAccountID` needs no category or payee text. It
    is sent with `payee_id`, no `payee_name` and no `category_id`. With no
    known payee ID: rejection `.missingTransferPayee`.
  - A row in `unlinkedSaverUpIDs` is always rejected with `.unlinkedSaver`,
    even if it has a category.
- Send one side only. YNAB creates the other
  ([API: `payee_id`](https://api.ynab.com/v1): "use the account transfer
  payee pointing to the target account").

### 3. Networking: `YNABClient.swift`
`YNABAccountSummary` gains `onBudget: Bool` (`on_budget`) and
`transferPayeeID: String?` (`transfer_payee_id`). `fetchPayees` keeps
dropping transfer payees.

### 4. `YNAB Reconciler/SaverLinks.swift` (new)
- `enum SaverLink: Codable { case ynabAccount(id: String), notInYNAB }`.
- `SaverLinksStore`: one JSON value in `UserDefaults` under `saverLinks`:
  `{ version: 1, planID, links: [upAccountID: SaverLink] }`. A different plan
  ID or an unreadable value loads as empty. There is one set, for the current
  plan, not one per account pair.
- The classification above as a pure function, and name suggestions: an
  unlinked Saver gets a suggestion when `PayeeNames.alike` agrees with exactly
  one eligible YNAB account and that account is alike to no other Saver.

### 5. `ReconcileViewModel.swift`
- `performRefresh` also fetches the YNAB accounts; keep them with
  `upAccounts`. Pass `transferLinks` in `reconciliationParameters`. The
  refresh needs the links before it can reconcile, so resolve them after both
  account lists arrive.
- `ActionRow.transfer`: `.linked(accountName:)` or
  `.unlinkedSaver(name:)`. A linked row has detail "No category needed" and
  is sendable. An unlinked row has detail "This Saver isn't linked yet" and
  `isSendable == false`.
- `toggleSelection`, `setCategory` and `prepareReview` accept a linked
  transfer without a category.
- A linked transfer is selected automatically the first time it appears. If
  the person unticks it, it stays unticked until the app is relaunched.
  Never while `balanceWarning` is set, the pushed log needs a reset, or the
  row is locked.
- In the review, a transfer's title is "Transfer to <YNAB account>" or
  "Transfer from <YNAB account>" and its category line "Transfer, no
  category".
- Changing links re-runs `reconcile()`. Sending logs the Up ID as today.

### 6. Views
- `ReconcileView.swift`: transfer rows show `arrow.left.arrow.right` before
  the detail text. An unlinked row has the status "Link Saver", an orange
  chevron and no selection circle; tapping it opens the Saver links screen.
- `RowDetailView.swift`: a linked transfer opens "Transfer": Date, Amount,
  then "In YNAB" with From, To and Category "Not needed", footer "YNAB adds
  this to both accounts. Money moved to a Saver isn't spending.", and a
  "Change Saver link" row. No payee or category editor.
- `SaverLinksView.swift` (new), title "Saver links": the intro "Choose the
  YNAB account that holds each Saver's money. Moves to and from it are then
  sent as transfers."; one row per Saver with the same ownership as the
  selected Up account, showing its YNAB account, "Not in YNAB", or an orange
  "Choose". A suggestion is prefilled with the caption "Suggested by name".
  Nothing is saved until "Confirm links"; rows still on "Choose" stay
  unlinked. Tapping a row lists the eligible YNAB accounts, then "Not in
  YNAB". Footer: "Choose "Not in YNAB" for a Saver your plan doesn't track.
  Its moves then ask for a category, as they do today. Tracking accounts
  aren't listed, because YNAB needs a category for those."
- `SettingsView.swift`: a "Saver links" row under "Up account", with the
  value "N to link" (orange) or "All linked". Hidden for "All accounts" and
  when there are no such Savers.

### 7. Report tool
`SAVER_LINKS=<upID>=<ynabAccountID>,…` in `.env`, passed as `transferLinks`.
Mark a linked move in the output with `· transfer`. Parse it in `report.sh`
(the value contains `=`, so split on the first one only).

### 8. Debug data
`-FixtureSharedAccount` starts with Shared account on when
`-FixtureSaverLinks` is also given. Joint Savers: Holiday, Rainy day, Home,
Car, Gifts. YNAB accounts: 2Up, Holiday, Rainy Day Fund, Home deposit.
`-FixtureSaverLinks` links the first three Savers, marks Gifts "Not in YNAB"
and leaves Car. Without it nothing is linked. "Transfer from Alex" comes from
an account Up doesn't list.

### 9. Docs
- `SPEC.md`: `transferAccount` in §2, pass 1t in §3, a §8 note (a transfer
  matched on amount alone can hide a wrong spending entry), §10.
- `API.md`: `transferAccount`, `transfer_payee_id`, `on_budget`, and creating
  a transfer.
- `ARCHITECTURE.md` "Sending": a transfer needs no category.
- `docs/privacy.md` §1, YNAB: one sentence that a transfer the user confirms
  also appears in the other YNAB account it names.
- `plans/README.md`: the new launch argument.

## Must not change
- Golden fixtures and existing engine tests, with no links set.
- The JSON of an ordinary transaction. `import_id` stays omitted.
- With "All accounts" selected, nothing is treated as a Saver move.

## Acceptance criteria
With `-FixtureSharedAccount -FixtureSaverLinks`:
1. Holiday and Rainy day are ticked, say "No category needed", and "2
   selected" shows.
2. "Transfer to Car" has no circle and says "Link Saver"; tapping it opens
   Saver links. Linking Car makes it a ticked transfer.
3. "Transfer from Alex" asks for a category, as an ordinary row.
4. Tapping Holiday shows the Transfer screen with no category editor.
5. Dry run: the payload for Holiday has `payee_id`, and no `payee_name` or
   `category_id`.
6. Marking Car "Not in YNAB" turns its row into an ordinary one that asks for
   a category.

With `-FixtureSharedAccount` alone:

7. Saver links shows "Suggested by name" for Holiday, Rainy day and Home, and
   leaving the screen without confirming saves nothing.

## Tests
Engine: transfers match out and in; the row for a different account isn't
matched; a spending entry of the same amount isn't matched, leaving one add
and one query; an ordinary purchase never takes a transfer row; two equal
moves to one Saver match one-to-one; a mistyped transfer is corrected in
pass 6 only for the same account; a linked inflow is never a repayment with
Shared account off; empty links give today's result. All assert
`identityHolds`.

Payload: transfer JSON exactly; ordinary JSON unchanged; both new rejections.

App (`SaverLinksTests`): every row of the classification table, including an
`INDIVIDUAL` account that is in Up's list; storage round trip; no stored value
loads as empty; another plan loads as empty; a link to a closed account
counts as unlinked; suggestions; automatic selection and staying unticked.

Not a milestone's last plan.

## To check on the phone
1. Send one real Saver move. YNAB shows it once in each account, with no
   category.
2. Refresh: it has gone from the list.
3. Whether YNAB marks the Saver's side cleared or uncleared.
