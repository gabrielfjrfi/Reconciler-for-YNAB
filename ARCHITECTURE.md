# iOS architecture

How the app is built. Read this before writing code. It started as the target
shape for porting `ynab_gap.py`; the "Layers", "Data flow" and "Testing"
sections describe the app as it is now (updated 2026-12-20).

## What this app is

An iPhone app that fetches transactions from Up Bank and YNAB, reconciles them,
shows what is missing, and enters the missing ones into YNAB. YNAB is
maintained **entirely by hand** — no direct import, no file import, payee names
typed from scratch and often shortened. The reconciler never assumes the two
sides agree on anything except the amount.

## What NOT to port

The reference implementation (`ynab_gap.py`) is a command-line tool that
generates an HTML page and serves it over localhost so a browser can push. On
iOS, almost all of that machinery disappears:

| Reference | iOS |
|---|---|
| `.env` file | Keychain |
| Local HTTP server | gone — the app calls YNAB directly |
| One-time push secret, `127.0.0.1` binding | gone — no browser, no cross-origin risk |
| Generated HTML, CSS, embedded JavaScript | SwiftUI |
| Category combobox in JS | native searchable picker |
| Payee `<datalist>` | native text field with suggestions |
| Confirmation modal | `.sheet` or `.confirmationDialog` |
| `.ynab_pushed.json` | SwiftData, or a JSON file in Application Support |
| `localStorage` for picks | in-memory, persisted with the rest of app state |
| argparse flags | Settings screen |

**Treat `ynab_gap.py` as reference only.** Use it to disambiguate the spec, not
as a porting target. If you find yourself writing an HTTP server or generating
HTML, stop.

One invariant from the reference **is** worth keeping, restated for this
context: the view layer never decides what a transaction is worth. Amounts and
dates come from the reconciler's own model, derived from Up. The UI chooses a
category, edits a payee, and re-pairs a shortlist — nothing else.

## Layers

```
TransactionKit/ (Swift package)
  TransactionKit      pure Swift, no UIKit, no networking, no I/O
    Money             integer cents
    Models, Reconciliation   the six passes from SPEC.md, split scoring
    SaverInterest            matches interest per Saver (SPEC.md §12)
    YNABPayloadBuilder       create-transaction requests
  Networking          URLSession, behind protocols so tests can fake it
    UpClient          pagination, de-dup by id
    YNABClient        transactions, categories, payees, create
    Credentials       Keychain
    ResponseCache     last good responses on disk
  ReconcileReport     command-line tool behind scripts/report.sh

YNAB Reconciler/ (app, SwiftUI)
  ReconcileViewModel  state, refresh, send; launch arguments for fake data
  ReconcileView       the action groups
  OpeningView         the greeting shown before the first refresh
  RowDetailView, SplitPickerView   one row; the ranked shortlist
  SaverLinks, SaverLinksView       which YNAB account holds each Up Saver
  CoveredPurchases    pairs a purchase with the "Cover from" transfer that paid for it
  SaverInterestRows, SaverInterestView   interest to enter; each Saver's category
  SaverBalances       each Saver's balance in Up beside its YNAB account
  ReviewSheet         confirm before sending (Face ID / passcode)
  AmountChip          what a category has left, in YNAB's colours
  SendResult          what the review card shows once everything has arrived
  SentAmountMotion    how the amounts on that card move, as values
  SetupView           guided setup: Up token, YNAB sign-in, plan and accounts
  SettingsView        start date and Shared account; opens the next three
  AccountSettingsView, AdvancedSettingsView, AboutView
  YNABAuthenticator, YNABTokenRelay, OAuthConfig
                      YNAB sign-in (authorization code + PKCE) through the
                      relay in relay/, which holds the client secret
  PushedLog           duplicate protection, Application Support
  SampleData, PreviewData, Fake*   sample mode and Debug fixtures
  AppTheme            shared colours and background
```

`TransactionKit` is the part that must be right, and the only part with golden
tests. Keep it free of everything else so those tests stay fast and total.

## Data flow

1. The Up token and the YNAB renewal token are in the Keychain; plan and
   account ids in `UserDefaults` (ids are not secret). YNAB access tokens
   are renewed through the relay.
2. A refresh fetches Up (paginated) and YNAB concurrently, plus categories,
   payees, both account lists and a year of the account's entries for suggestions, and caches the last successful responses to disk.
   It also reads what each category has left this month, which is never cached and never fails the refresh.
3. `Reconciler` turns the two arrays into a `Reconciliation` value — pure, and
   fast enough to re-run whenever the user changes a shortlist pick.
4. The UI renders the four action groups from that value.
5. Selected rows become a create request; on success their Up ids go into the
   pushed log and the rows lock.

Re-running the reconciler on every pick change is simpler than mutating the
result in place, and cheap at this scale.

The "Savers" section under the balances card compares balances from the two account lists. They are
separate from the engine: they never affect the balance identity, the totals or
what can be sent.

## Savers and shared accounts

Saver links are kept in `UserDefaults` for the current YNAB plan
(`saverLinks`, with a version). `SaverDirectory` decides how a move is treated:
linked is a transfer; "Not in YNAB" is an ordinary row; a Saver in Up's list
with the same ownership as the selected account but no link can't be sent;
anything else is an ordinary row. A link counts only while its YNAB account is
open, on budget and not the one being reconciled.

"Shared account" is one setting, off by default. The app asks about it once per
Up account when Up's `ownershipType` disagrees with it.

**Saver interest** is a setting (`saverInterest`; missing: not asked yet), off
until the person agrees on the main screen, because it reads YNAB accounts the
app didn't read before. When it is on, a refresh reads the transactions of each
linked Saver in Up's list, and then only the YNAB accounts of the Savers that
were paid interest. `SaverInterest` matches the two; the six passes never see
interest, and it never counts towards the everyday account's difference. If any
of these reads fails, the refresh still succeeds without interest, and the main
screen says it wasn't checked.

All interest still to enter is one row with one tick, never partly ticked. It
can be ticked once every payment has a category. Interest entered with a slightly
different amount shows under **These amounts don't match**.

## Suggested categories

`CategoryHabits` is built from the last 12 months of the reconciled YNAB account.
A row without a category shows the one last used for the same payee. It is only
a suggestion: the row isn't ticked, and can't be sent, until the person confirms
it with the radio button or chooses another. These extra entries never reach the
engine, and if they can't be read the refresh still succeeds.

A purchase covered from a Saver also looks at the Saver. `CategoryHabits` learns
the categories of the purchases each YNAB account covered: a transfer in, and a
purchase of exactly the opposite amount made the same day or up to 7 days before.
When purchases with different categories fit a transfer equally well, it teaches
nothing. With nothing learned, the one category named like the Saver counts. A
Saver with one category goes before the payee; with several, the payee's usual
category goes first, and the Saver's latest is only suggested for a new payee.

For Saver interest the order is: the category of the latest entry for interest in
the Saver's YNAB account; that of an entry matched to its interest; the only
category the Saver covers; the one category named like the Saver. When two Savers
share a YNAB account, only the name counts. Ready to Assign is never suggested
but can be chosen.

## What each category has left

The category card shows YNAB's own amount beside each category
(`categoryBalances`, in memory only). It is for the month of today's date on the
phone, whatever the start date, and doesn't subtract entries that haven't been
sent. Ready to Assign shows none. The amount is a chip (`AmountChip`) with YNAB's own
colours: red when overspent, yellow when its target still needs money this month,
grey at $0.00 and green otherwise. `CategoryAmountState` decides which, in that
order, here and on the card after a send (API.md has the rule). If the amounts
can't be read, the card has none and says nothing.

## The picker on a phone

The shared-cost shortlist is the most intricate part of the UI and it is wanted
on the phone, not deferred to desktop. Suggested shape:

- The row shows the pre-selected purchase, your share, and the repayment it was
  paired with. A block with nothing pre-selected shows the repayment itself and
  is visibly flagged.
- Tapping opens a sheet listing every candidate, best first, each showing its
  score, the resulting share, and its reason strings in plain words. Ties are
  labelled joint best and nothing is pre-selected.
- A "not a split" option puts the bill and the repayment back as separate rows.
- Changing a pick re-runs the reconciler and the totals update.

Reason strings from the scorer (`exactly half`, `same category`, `leaves a
round 37.00`) are already human-readable. Show them; the point of the score is
that it can be argued with.

## Sending

Tick rows to include them, then review before sending. The review sheet shows
date, payee, category and amount per row, plus **what each YNAB account will
move by**: the everyday account, then the Savers. These amounts stay in the card
with the Send button while the list scrolls, unless they would take about half
the screen; then they end the list.

A row cannot be sent without a category: a category has to resolve to a real
id, so typing alone is not a choice. The exception is a transfer to or from a
linked Saver, which has no category. Nothing is ticked automatically: the person
ticks a transfer like any other row. A payee, by contrast, is free text — the
suggestion list is a convenience, not a constraint.

**A purchase covered from a Saver is one row.** Up has no field that links the
two, so `CoveredPurchases` pairs an unsent "Cover from …" transfer with an
unsent purchase of exactly the opposite amount made at or before it, closest in
time first. The pair has one row, one tick and one line in the review, and
counts as one transaction. The engine doesn't know about it: the request still
holds two entries, so a wrong pairing can't change what YNAB gets.

**After a send the app reads YNAB again** (entries and account balances, not
Up), reconciles against them and returns to the top of the main screen with the
new results. `lastRefreshDate` doesn't change, because Up wasn't read. If an
entry isn't there yet it reads once more after 3 seconds; what is still missing
shows under "Sent".

**The Saver side of a transfer** is created by YNAB, always uncleared. If the
person agreed, the app sets it to cleared right after a send, once the log is
saved: only for transfers this app has just sent, only when the side sent was
cleared, and nothing but `cleared`. The ids come from the answer to the create,
or after an unclear answer from the entries that have arrived (below), also when
the check before the next Send finds them. A refresh never changes YNAB, so a
transfer that only a refresh finds keeps its Saver side uncleared. A failure
here is never a failed send: the review closes and the main screen says to clear
it in YNAB. The first Send with such a transfer asks, before Face ID. The answer
is `clearSaverSide` in the settings (missing: not asked yet) and can be changed
in Advanced. When it is no, the review says that the Saver side will stay
uncleared.

**Saver interest** goes in the same request as the other entries, after them,
each payment in its Saver's own YNAB account. In the review it counts under the
Savers, never under the everyday account.

**What the categories have left after a send.** When everything in the review has
arrived, the card stays open and shows each category it used: the amount now,
as a chip, and a bar with how much of what it had is still there (after money came in,
the bar fills up from what it had). The card starts at the amount before: a gray chip
shows what changed, then the amount and bar move to the new one (`SentAmountMotion`).
Reduce Motion shows the new amounts at once. VoiceOver also says what it was. That amount is read at the check just before the create, at the same time
as the entries, or comes from the last refresh if that read fails. If no amount
has changed (targets don't count), the app reads once more after 3 seconds. Each
of these reads is tried once and given up after 5 seconds, so that the create stays close to its check.
They can't stop, repeat or fail a send; without them the review closes straight
away. The new results are installed behind the card, and the send ends
(`completedSendCount`) when the card has gone. Without a category other than Ready
to Assign, nothing is read.

### Duplicate protection

Since `import_id` is omitted (see API.md), YNAB doesn't prevent duplicates.
Two things do.

**The pushed log** maps Up transaction id to a timestamp. It lives on one phone.
Its ids are also the engine's `sentIDs`: of two equal purchases on the same day,
YNAB's entry is matched to the one that was sent (SPEC.md §3, pass 1).

**The check just before sending** covers another phone, and a send whose answer
got lost. After Face ID, the app reads the YNAB account again, reconciles the Up
transactions in memory against it and rebuilds the request. If it equals the
reviewed one, it is sent. Otherwise nothing is sent: the review is replaced by
one without the rows that are already there, and the person confirms again. The
app sends exactly what was shown, or nothing. With interest in the review, or in
the unresolved send below, the Savers' YNAB accounts are read and matched again
too; if one can't be read, nothing is sent. Two people sending within the
same second or two can still create a duplicate.

After a timeout, a lost connection, a 5xx or an unreadable answer, the app reads
YNAB again to find out what happened. Matching can't tell whether an entry is
the one just sent or an equal one, so it compares with the ids YNAB held at the
check before the first attempt: an entry sent has **arrived** when YNAB holds a
new one, in the account it was sent to, with the same date, amount and category
(or transfer account). What
arrived is logged as sent straight away, before the results are shown. If
everything arrived, it counts as sent. If some did, the review stays without
those rows. If nothing did, or YNAB can't be read, the app says so, logs nothing,
and never says that nothing was sent. It never repeats a create by itself. After
a clear success, the log is saved before YNAB is read again.

What hasn't arrived yet is the **unresolved send** (`UnresolvedSend`), in memory
only. The check before the next Send and a refresh both look for late arrivals
first. It is forgotten when everything in it has arrived, when the YNAB plan or
account changes, or when a later send has a clear success or is refused by YNAB.
If the app is closed before that, it is lost.

**A share logs two ids** — the purchase and the repayment — or the repayment
could be sent again on its own afterwards. **A covered purchase logs two ids**
as well, the purchase's and the cover's.

Only rows that can be sent (**Enter in YNAB**, **Enter your half**) are locked
by the log. A correction on a purchase the app sent carries the same Up id, but
the fix in YNAB is still to be made, so it stays under **These amounts don't match**.

Provide a way to clear it, with a warning that re-sending duplicates in YNAB.
The self-correcting property is worth surfacing: anything already pushed will
match on the next refresh and drop off the list by itself.

## Security and privacy

Both tokens live in the Keychain, with an accessibility of
`kSecAttrAccessibleWhenUnlockedThisDeviceOnly` — these are bank and budget
credentials and should not migrate to a new device via backup.

Never log a token, never put one in an error message, never write one to the
cached responses on disk. Sending to YNAB asks for Face ID or the passcode
(`LocalAuthentication`).

Cached API responses contain the user's full transaction history. Store them in
Application Support with file protection, not in Documents, and exclude them
from iCloud backup unless the user opts in.

## Testing

`TransactionKit` is tested against `Fixtures/` and the expected output, as
described in SPEC.md §11. Those tests are the contract: if the port disagrees
with the fixtures, the port is wrong.

Networking is tested against the same fixture JSON through a faked protocol —
decoding, pagination across a synthetic `links.next`, and de-duplication.

The UI needs no golden tests, but the balance identity should be asserted in
the view model after every reconcile, because it catches a whole class of
mistake for one line of code.

App tests (Swift Testing) are in `YNAB ReconcilerTests/` and run through
`scripts/test.sh` on the iPhone 18 Pro simulator. They load data from the app
bundle (`SampleData/`), never from repo paths.

A pull request is green when the whole unit plan (`scripts/test.sh`), the
engine tests (`scripts/test.sh core`) and the Release build
(`scripts/test.sh release`) pass on the owner's Mac. TestFlight builds are uploaded from the
Mac too, and their build numbers are set at upload. Xcode Cloud is the backup,
started only when the Mac isn't available. Details: `plans/README.md`.

## Deliberately out of scope for v1

Multiple accounts on either side, amount corrections pushed via `PATCH`,
deleting YNAB rows, widgets, notifications, and delta sync via
`last_knowledge_of_server`. Corrections and deletions touch rows the user
entered by hand and are safer left to the YNAB app.
