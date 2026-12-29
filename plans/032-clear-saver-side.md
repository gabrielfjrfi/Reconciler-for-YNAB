# 032 — Both sides of a transfer are cleared

Build after plan 030 is merged: it uses that plan's way of finding what arrived.

## Goal
When the app sends a transfer to or from a Saver as cleared, the Saver side is
cleared in YNAB too. The app asks once before doing this.

## Why
YNAB creates the other side of a transfer itself, always as uncleared, whatever
the app sends. Every transfer sent so far had to be cleared by hand.

Tried on 2026-12-29 on four real transfers, with the owner's approval: setting
only the Saver side to cleared was accepted, and the everyday side, the amounts
and both balances stayed the same.

## Scope
Networking, the app, the privacy policy and their tests. No engine rule changes.

### 1. Networking
- `createTransactions` also returns, for each transfer created, the id of its
  other side: `transactions[].transfer_transaction_id` in YNAB's answer. Missing
  or null is not an error.
- `YNABTransaction` decodes `transfer_transaction_id` (optional). Matching
  ignores it.
- New `markCleared(planID:transactionIDs:)`: one
  `PATCH /plans/{id}/transactions` with only `id` and `cleared: "cleared"` for
  each. Setting the same value twice is harmless, so it may be retried like a
  read.

### 2. `YNAB Reconciler/ReconcileViewModel.swift`, after a send
- Only for transfers this app has just sent, only when the side sent was
  `cleared`, and only when the person agreed (section 3).
- After a clear success the ids come from the create's answer. After an unclear
  one, from the entries that plan 030 says have arrived.
- It runs after the pushed log is saved, before YNAB is read again.
- If it fails, the send is still a success: the review closes as usual and the
  main screen says "Sent. The Saver side couldn't be marked as cleared, so do
  that in YNAB." It is never reported as a failed send, and no create is
  repeated.

### 3. Asking once
- The first Send of a review with a transfer sent as cleared asks, before Face
  ID, in a system alert: "Mark the Saver side as cleared?" / "YNAB leaves the
  other side of a transfer uncleared. The app can mark it as cleared right after
  sending. It changes nothing else, and you can turn this off in Settings." Buttons: "Mark as cleared" and "Leave
  uncleared".
- Either answer goes on with the send. The answer is kept in the settings and can
  be changed in Settings, Advanced, under Sending: "Mark the Saver side of
  transfers as cleared". The switch is off until answered. Turning it on there
  counts as the answer. The app never asks again.
- When the answer is no, a review with a transfer that will be sent as cleared
  says so under the Saver lines, in small secondary text: "The Saver side will
  stay uncleared in YNAB." When the lines move to the end of the list, it goes
  with them. Before the question has been answered, there is no label.
- A dry run and sample mode don't ask.

### 4. `docs/privacy.md`
In section 1, YNAB, replace the text from "Where the user confirms a transfer" to
the end of the bullet with:

> Where the user confirms a transfer to or from a savings account, YNAB
> automatically creates the corresponding entry in that other account.
>
> **Limited modification of existing entries.** The app modifies an existing
> entry in YNAB in one circumstance only. Immediately following the submission of
> a transfer confirmed by the user, and provided that the user has consented
> within the app, the app may update the cleared status of the corresponding
> entry that YNAB has created in the other account, so that it is consistent with
> the status of the transfer submitted. That modification is confined to the
> cleared status of entries arising from transfers submitted through the app; no
> other attribute of those entries is altered. Consent may be withdrawn at any
> time in the app's settings. Save as expressly stated in this paragraph, the app
> does not edit, flag or delete existing transactions, and makes no other change
> to the user's plan.

Set "Last updated" to the day of the merge. The page goes live with the merge,
shortly before the build reaches testers.

### 5. Other docs
- `docs/support.md`: correct "It never edits" in the same sense, in plain words.
- `API.md`: the other side starts uncleared; `transfer_transaction_id`; the PATCH.
- `ARCHITECTURE.md`, "Sending".

### 6. Debug data
The fake YNAB creates the Saver side as uncleared, returns its id, and accepts
the PATCH. `-FixtureClearFails` makes the PATCH answer 500.

### 7. The picker's suggestions look suggested
Asked for by the owner on 2026-12-29, and unrelated to the rest; it is here so
that it goes in the same build. In the category card, the rows under "Suggested"
get the same look as a suggestion in the list: the `sparkle` diamond before the
name, and both in `AppTheme.suggestion`. The header stays orange. The same
category further down, in its own group, stays white. VoiceOver reads "Suggested
category: Holiday trip" there. A chosen one keeps its checkmark. It applies to
every row's picker, not only to covered purchases.

## Must not change
- The JSON of a create, matching, the golden fixtures and the pushed log.
- Entries the app didn't just send are never touched, nor is anything but
  `cleared`.
- Pending entries sent as uncleared stay uncleared on both sides.
- Stored settings load as before; a missing answer means "not asked yet".

## Acceptance criteria
With `-FixtureSharedAccount -FixtureSaverLinks -FixtureCoveredPurchase`:
1. The first Send asks. "Mark as cleared" goes on and ends on "Reconciled".
2. "Leave uncleared" sends too, with no PATCH.
3. Advanced settings shows the switch with the answer given, and it can be changed.
4. With `-FixtureClearFails`, the send ends on the main screen with the message
   from section 2, and nothing is left to sort.
5. A send with no transfer never asks.
6. With the switch off, the review of a covered purchase shows "The Saver side
   will stay uncleared in YNAB." With it on, or with no transfer in the review,
   it doesn't.
7. Tapping Car Rental's row shows "Holiday trip" and "Transport" under
   "Suggested" with the diamond, in lavender; under "Everyday" both are white.
   It holds at the largest text size.

## Tests
- Networking: the PATCH body holds only `id` and `cleared`; other-side ids are
  read, also when missing.
- Sending: only the Saver sides of what was just sent; none when the side sent is
  uncleared, when the answer is no, or for a purchase; one POST in every case,
  also when the PATCH fails; an unclear answer that turns out to have arrived.
- Settings saved by the previous version load with "not asked yet".

Not a milestone's last plan.
