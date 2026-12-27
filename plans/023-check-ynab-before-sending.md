# 023 — Check YNAB just before sending

## Goal
Two people can use the app on the same YNAB plan without entering things
twice. Just before sending, the app reads YNAB again. If something in the list
is already there, nothing is sent, that row is taken out, and the person
confirms the rest.

## Why
The log of sent transactions lives on one phone, so neither phone knows what
the other sent. An out-of-date list is the main risk.

Reading the code for this plan turned up two related faults:
- `RetryingHTTPClient` repeats **every** request on a 5xx answer, up to five
  times. For a create request, YNAB may already have saved the first one, so
  this can create duplicates by itself.
- After a lost connection or a timeout the app says "Nothing was sent", which
  it can't know.

`import_id` stays out: it would turn on payee renaming and YNAB's own 10-day
matching (`API.md`).

Mockup: screen 8.

## Prerequisites
Plan 020 built first, so that a transfer entered on the other phone is recognised.

## Scope

### 1. `TransactionKit/Sources/Networking/HTTPTransport.swift`, `YNABClient.swift`
`execute(_:retriesServerErrors: Bool = true)`. `createTransactions` passes
`false`: a 5xx throws `serverFailure` at once. A 429 is still retried, because
YNAB refused the request.

### 2. `YNAB Reconciler/ReconcileViewModel.swift`, `confirmSend`
Order: sign-in check, Face ID or passcode, **check**, send. Dry run and sample
mode still stop before all of this.

The check:
1. Fetch the account's YNAB transactions from the start date of the last
   refresh (`reconciledStartDate`; keep the value even when the caption is
   cleared), for the plan and account the review was built for.
2. Reconcile the Up transactions already in memory against them.
3. Rebuild the request from the same selections.
4. If it equals the reviewed request, send it.
5. Otherwise install the new reconciliation, replace `review` with one built
   from the rows still to send, and send nothing. The person taps Send again,
   which runs everything again, including Face ID.

If no rows are left, keep the sheet open with the message and no Send button.

`SendReview` gains `removed: [RemovedRow]`: the reviewed row plus a reason,
`.alreadyInYNAB` (now matched) or `.differentAmount` (now a correction or
anything else that isn't sendable).

If the check itself fails, nothing is sent: "Couldn't check YNAB first.
Nothing was sent. Try again." A 401 keeps today's behaviour and message.

### 3. Honest results after sending

| What happened | Message |
|---|---|
| 400–499, 429 after retries, or no connection could be made (`notConnectedToInternet`, `cannotFindHost`, `cannotConnectToHost`, `dnsLookupFailed`) | "Nothing was sent. Try again in a moment." (existing special cases keep theirs) |
| Anything else after the request left: timeout, connection lost, 5xx, unreadable or unexpected answer | "YNAB may have received these. Tap Send to check again: anything already there won't be sent twice." |

In the second case nothing goes in the pushed log. The next tap runs the
check, which finds whatever arrived.

### 4. `YNAB Reconciler/ReviewSheet.swift`
When `removed` isn't empty:
- A card on top: "N transaction(s) already in YNAB" and "It was added after
  your last refresh, so it won't be sent again. Nothing has been sent yet."
  (plural: "They were added…, so they won't be sent again.").
- A section "Already in YNAB" with those rows. A `.differentAmount` row adds
  "In YNAB with a different amount. See the list."
- "N transactions to send", then the button "Send the other N".

While checking, the button is disabled and reads "Checking YNAB…"; while
sending, "Sending…".

### 5. Debug data
`-FixtureSharedAccount -FixtureSaverLinks -FixtureAlreadyInYNAB`: the check
finds Greengrocer already entered. A fake client answers the check and the
send, and Face ID is skipped for this fixture only (`confirmOwner`).

### 6. Docs
`ARCHITECTURE.md` "Duplicate protection" and `API.md` (creating transactions,
and the error table: a create is never repeated after a 5xx).

## Must not change
- Nothing is sent without the review screen and Face ID or passcode.
- The pushed log's format and meaning. Retries of read requests.
- No change to a request between review and sending: the app sends exactly
  what was shown, or nothing.

## Acceptance criteria
With the arguments above, Greengrocer in Groceries, Alex in Ready to Assign:
1. Send shows "1 transaction is already in YNAB", lists Greengrocer under
   "Already in YNAB", and the button says "Send the other 3".
2. "Outstanding afterwards" is -$100.00 before and after the change.
3. "Send the other 3" sends exactly those three and closes the sheet.

## Tests
Networking: a create gets one attempt on a 500 and retries on a 429; a read
still retries on a 500.

App (`SendCheckTests`, fake transport): unchanged YNAB sends once; a matching
entry stops the send, makes no POST and leaves the pushed log alone; the second
confirm sends the rest; a transfer entered on the other phone is caught; an
entry $1.00 off is `.differentAmount`; all rows gone; a failed check makes no
POST; each row of the results table; after a timeout that YNAB did save, the
next confirm sends nothing twice. `unauthorizedSendIsNotRetriedAndLeavesThePushedLogAlone`
passes unedited.

Last plan of this group: run the whole unit plan.

## To check on the phone
Both phones refresh, one sends an entry, then the other tries to send the
same one: it is taken out of the list.

## Known limit
Two people sending within the same second or two can still create a
duplicate. It then shows under "Check these yourself" on the next refresh.
